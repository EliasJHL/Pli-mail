// pli-proton connects Pli to Proton Mail through hydroxide, a third-party open-source bridge.
// It speaks JSON lines on stdin and stdout, never prompts on a terminal, and never prints secrets
// other than the bridge password it was asked to create.
//
//	pli-proton auth          sign in and create a bridge password
//	pli-proton serve         serve IMAP over TLS on 127.0.0.1 until stdin closes
//	pli-proton logout USER   forget a user's stored session and local index
package main

import (
	"bufio"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math/big"
	"net"
	"net/url"
	"os"
	"strings"
	"time"

	imapserver "github.com/emersion/go-imap/server"

	"github.com/emersion/hydroxide/auth"
	"github.com/emersion/hydroxide/config"
	"github.com/emersion/hydroxide/events"
	imapbackend "github.com/emersion/hydroxide/imap"
	"github.com/emersion/hydroxide/protonmail"
)

const (
	apiEndpoint = "https://mail.proton.me/api"
	appVersion  = "Other"
)

type message map[string]any

var (
	out = json.NewEncoder(os.Stdout)
	in  = bufio.NewScanner(os.Stdin)
)

func send(m message) { _ = out.Encode(m) }

func fail(err error) {
	send(message{"step": "error", "message": err.Error()})
	os.Exit(1)
}

func receive(into any) {
	if !in.Scan() {
		os.Exit(1) // Pli went away
	}
	if err := json.Unmarshal(in.Bytes(), into); err != nil {
		fail(fmt.Errorf("invalid request"))
	}
}

func newClient() *protonmail.Client {
	return &protonmail.Client{RootURL: apiEndpoint, AppVersion: appVersion}
}

func main() {
	if len(os.Args) < 2 {
		fail(errors.New("usage: pli-proton auth|serve|logout"))
	}
	switch os.Args[1] {
	case "auth":
		authenticate()
	case "serve":
		serve()
	case "logout":
		if len(os.Args) < 3 {
			fail(errors.New("usage: pli-proton logout USER"))
		}
		logout(os.Args[2])
	default:
		fail(errors.New("unknown command"))
	}
}

// authenticate follows hydroxide's own sign-in, step by step, asking Pli instead of a terminal.
func authenticate() {
	var request struct{ Username, Password string }
	receive(&request)
	c := newClient()

	info, err := c.AuthInfo(request.Username)
	if err != nil {
		fail(err)
	}
	a, err := c.Auth(request.Username, request.Password, info, nil)
	var verification *protonmail.HumanVerificationRequiredError
	if errors.As(err, &verification) {
		q := url.Values{}
		q.Set("methods", strings.Join(verification.Details.Methods, ","))
		q.Set("token", verification.Details.Token)
		send(message{"step": "verification", "url": "https://verify.proton.me/?" + q.Encode()})
		var next struct{ Action string }
		receive(&next)
		a, err = c.Auth(request.Username, request.Password, info, &verification.Details)
	}
	if err != nil {
		fail(err)
	}

	if a.TwoFactor.Enabled != 0 {
		if a.TwoFactor.TOTP != 1 {
			fail(errors.New("only authenticator-app codes are supported for two-factor sign-in"))
		}
		send(message{"step": "totp"})
		var code struct{ Code string }
		receive(&code)
		scope, err := c.AuthTOTP(code.Code)
		if err != nil {
			fail(err)
		}
		a.Scope = scope
	}

	mailboxPassword := request.Password
	if a.PasswordMode == protonmail.PasswordTwo {
		send(message{"step": "mailboxPassword"})
		var mailbox struct{ Password string }
		receive(&mailbox)
		mailboxPassword = mailbox.Password
	}

	salts, err := c.ListKeySalts()
	if err != nil {
		fail(err)
	}
	if _, err := c.Unlock(a, salts, mailboxPassword); err != nil {
		fail(err)
	}
	secretKey, bridgePassword, err := auth.GeneratePassword()
	if err != nil {
		fail(err)
	}
	cached := &auth.CachedAuth{Auth: *a, LoginPassword: request.Password, MailboxPassword: mailboxPassword, KeySalts: salts}
	if err := auth.EncryptAndSave(cached, request.Username, secretKey); err != nil {
		fail(err)
	}
	send(message{"step": "done", "bridgePassword": bridgePassword})
}

// serve runs IMAP on a random loopback port with a certificate made for this run only.
// Pli pins its fingerprint, so no other certificate is accepted and nothing leaves the Mac.
func serve() {
	certificate, fingerprint, err := ephemeralCertificate()
	if err != nil {
		fail(err)
	}
	listener, err := tls.Listen("tcp", "127.0.0.1:0", &tls.Config{
		Certificates: []tls.Certificate{certificate},
		MinVersion:   tls.VersionTLS13,
	})
	if err != nil {
		fail(err)
	}
	server := imapserver.New(imapbackend.New(auth.NewManager(newClient), events.NewManager()))
	go func() {
		if err := server.Serve(listener); err != nil {
			fail(err)
		}
	}()
	send(message{"step": "ready", "port": listener.Addr().(*net.TCPAddr).Port, "fingerprint": fingerprint})
	// Pli holds stdin open; when it quits or crashes, the bridge stops with it.
	_, _ = io.Copy(io.Discard, os.Stdin)
	os.Exit(0)
}

func ephemeralCertificate() (tls.Certificate, string, error) {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return tls.Certificate{}, "", err
	}
	serial, err := rand.Int(rand.Reader, new(big.Int).Lsh(big.NewInt(1), 120))
	if err != nil {
		return tls.Certificate{}, "", err
	}
	template := &x509.Certificate{
		SerialNumber: serial,
		Subject:      pkix.Name{CommonName: "127.0.0.1"},
		IPAddresses:  []net.IP{net.IPv4(127, 0, 0, 1)},
		NotBefore:    time.Now().Add(-time.Minute),
		NotAfter:     time.Now().Add(7 * 24 * time.Hour),
		KeyUsage:     x509.KeyUsageDigitalSignature,
		ExtKeyUsage:  []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
	}
	der, err := x509.CreateCertificate(rand.Reader, template, template, &key.PublicKey, key)
	if err != nil {
		return tls.Certificate{}, "", err
	}
	sum := sha256.Sum256(der)
	return tls.Certificate{Certificate: [][]byte{der}, PrivateKey: key}, hex.EncodeToString(sum[:]), nil
}

// logout removes what hydroxide keeps for a user: the encrypted session and the local index.
func logout(username string) {
	path, err := config.Path("auth.json")
	if err != nil {
		fail(err)
	}
	auths := map[string]string{}
	if data, err := os.ReadFile(path); err == nil {
		_ = json.Unmarshal(data, &auths)
	}
	delete(auths, username)
	data, _ := json.Marshal(auths)
	if err := os.WriteFile(path, data, 0o600); err != nil {
		fail(err)
	}
	if index, err := config.Path(username + ".db"); err == nil {
		_ = os.Remove(index)
	}
	send(message{"step": "done"})
}
