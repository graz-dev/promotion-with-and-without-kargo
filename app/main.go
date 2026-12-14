// Command one-release is the demo app for "One Release, Two Ways".
//
// Every release is built from this same source. The Dockerfile sets the
// version, the colour and the simulated bug at build time with -ldflags -X.
// PAYMENT_PROVIDER and ENV_NAME come from a ConfigMap at runtime.
package main

import (
	"encoding/json"
	"fmt"
	"html/template"
	"log"
	"net/http"
	"os"
)

// Set at build time with -ldflags "-X main.version=... -X main.colour=...".
var (
	version = "0.0.0-dev"
	colour  = "grey"
	// checkoutBug simulates a code bug shipped in a release. It is there on
	// purpose: the demo needs a release that Kubernetes reports as Healthy
	// while /api/checkout is broken for every user.
	checkoutBug = "false"
)

// needsProvider reports whether this release reads PAYMENT_PROVIDER.
// The payment integration shipped in 1.1.0.
func needsProvider() bool {
	var major, minor int
	fmt.Sscanf(version, "%d.%d", &major, &minor)
	return major > 1 || (major == 1 && minor >= 1)
}

type checkoutResponse struct {
	Status   string `json:"status,omitempty"`
	Provider string `json:"provider,omitempty"`
	Error    string `json:"error,omitempty"`
}

// checkout returns the HTTP status and JSON body of /api/checkout.
func checkout() (int, checkoutResponse) {
	provider := os.Getenv("PAYMENT_PROVIDER")
	switch {
	case checkoutBug == "true":
		return http.StatusInternalServerError, checkoutResponse{Error: "checkout failed"}
	case needsProvider() && provider == "":
		return http.StatusInternalServerError, checkoutResponse{Error: "payment provider not configured"}
	default:
		return http.StatusOK, checkoutResponse{Status: "ok", Provider: provider}
	}
}

var page = template.Must(template.New("page").Parse(`<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta http-equiv="refresh" content="5">
<title>{{.Env}} · v{{.Version}}</title>
<style>
  html, body { margin: 0; height: 100%; }
  body { background: {{.Colour}}; color: #fff; font-family: system-ui, sans-serif;
         display: flex; flex-direction: column; justify-content: center; align-items: center;
         text-align: center; text-shadow: 0 2px 8px rgba(0,0,0,.35); }
  .env { font-size: 8vmin; text-transform: uppercase; letter-spacing: .1em; }
  .version { font-size: 30vmin; font-weight: 800; line-height: 1; }
  .facts { font-size: 6vmin; margin-top: 3vmin; }
</style>
</head>
<body>
  <div class="env">{{.Env}}</div>
  <div class="version">v{{.Version}}</div>
  <div class="facts">PAYMENT_PROVIDER: {{if .Provider}}{{.Provider}}{{else}}not set{{end}}</div>
  <div class="facts">checkout: {{if .CheckoutOK}}✅ ok{{else}}❌ {{.CheckoutStatus}}{{end}}</div>
</body>
</html>`))

func main() {
	mux := http.NewServeMux()

	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) {
		status, _ := checkout()
		page.Execute(w, map[string]any{
			"Env":            os.Getenv("ENV_NAME"),
			"Version":        version,
			"Colour":         colour,
			"Provider":       os.Getenv("PAYMENT_PROVIDER"),
			"CheckoutOK":     status == http.StatusOK,
			"CheckoutStatus": status,
		})
	})

	// Kubernetes health: always 200, in every version.
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte("ok\n"))
	})

	mux.HandleFunc("GET /api/checkout", func(w http.ResponseWriter, r *http.Request) {
		status, body := checkout()
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(status)
		json.NewEncoder(w).Encode(body)
	})

	log.Printf("one-release v%s (%s) listening on :8080, env=%q", version, colour, os.Getenv("ENV_NAME"))
	log.Fatal(http.ListenAndServe(":8080", mux))
}
