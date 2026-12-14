module app.pli/protonbridge

go 1.26.0

require (
	github.com/emersion/go-imap v1.2.1
	github.com/emersion/hydroxide v0.0.0
)

require (
	github.com/ProtonMail/go-crypto v1.5.2 // indirect
	github.com/cloudflare/circl v1.6.5 // indirect
	github.com/emersion/go-bcrypt v0.0.0-20170822072041-6e724a1baa63 // indirect
	github.com/emersion/go-message v0.18.2 // indirect
	github.com/emersion/go-sasl v0.0.0-20241020182733-b788ff22d5a6 // indirect
	go.etcd.io/bbolt v1.5.0 // indirect
	golang.org/x/crypto v0.58.0 // indirect
	golang.org/x/sys v0.49.0 // indirect
	golang.org/x/text v0.43.0 // indirect
)

// Pinned, vendored source: see third_party/hydroxide/VENDORED.
replace github.com/emersion/hydroxide => ./third_party/hydroxide
