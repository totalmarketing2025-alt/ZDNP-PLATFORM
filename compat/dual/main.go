package main

import (
	"context"
	"crypto/rand"
	"embed"
	"encoding/hex"
	"fmt"
	"io"
	"io/fs"
	"net"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"runtime"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

//go:embed web
var app embed.FS

const api = "https://zdnp-e-podnesoci-app-api.totalmarketing2025.workers.dev"

var startupError = func(message string) { panic(message) }

func main() {
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		startupError("Не може да се отвори локална врска. Затворете ја апликацијата и обидете се повторно.")
		return
	}
	host := listener.Addr().String()
	origin := "http://" + host
	var key [32]byte
	if _, err = rand.Read(key[:]); err != nil {
		startupError("Не може да се започне безбедна сесија. Рестартирајте го компјутерот.")
		return
	}
	prefix := "/" + hex.EncodeToString(key[:]) + "/"
	start := origin + prefix
	site, _ := fs.Sub(app, "web")
	files := http.FileServer(http.FS(site))
	upstream, _ := url.Parse(api)
	var mu sync.Mutex
	var session string
	// Never let a late reply from a previous login change the current account.
	type requestEpoch struct{}
	var epoch uint64
	var touched atomic.Int64
	touched.Store(time.Now().Unix())
	test := len(os.Args) == 2 && os.Args[1] == "--self-test"
	qa := len(os.Args) == 2 && os.Args[1] == "--qa-local"
	proxy := &httputil.ReverseProxy{
		ErrorHandler: func(w http.ResponseWriter, r *http.Request, err error) {
			w.Header().Set("Content-Type", "application/json; charset=utf-8")
			w.WriteHeader(http.StatusBadGateway)
			io.WriteString(w, `{"error":"Нема врска со серверот. Проверете ја мрежата и обидете се повторно."}`)
		},
		Rewrite: func(p *httputil.ProxyRequest) {
			p.SetURL(upstream)
			p.Out.Header.Del("Cookie")
			p.Out.Header.Del("Referer")
			p.Out.Header.Del("Authorization")
			p.Out.Header.Set("Origin", api)
			mu.Lock()
			defer mu.Unlock()
			path := p.Out.URL.Path
			if path == "/api/login" {
				epoch++
				session = ""
			}
			p.Out = p.Out.WithContext(context.WithValue(p.Out.Context(), requestEpoch{}, epoch))
			if session != "" && path != "/api/login" {
				p.Out.AddCookie(&http.Cookie{Name: "sid", Value: session})
			}
			if path == "/api/logout" {
				epoch++
				session = ""
			}
		},
		ModifyResponse: func(r *http.Response) error {
			mu.Lock()
			defer mu.Unlock()
			sent, ok := r.Request.Context().Value(requestEpoch{}).(uint64)
			path := r.Request.URL.Path
			if ok && sent == epoch {
				if r.StatusCode == 401 || (path == "/api/change-password" && r.StatusCode/100 == 2) {
					session = ""
					epoch++
				} else if path == "/api/login" && r.StatusCode/100 == 2 {
					for _, c := range r.Cookies() {
						if c.Name == "sid" {
							if b, e := hex.DecodeString(c.Value); e == nil && len(b) == 32 {
								session = c.Value
							}
						}
					}
				}
			}
			r.Header.Del("Set-Cookie")
			r.Header.Del("Access-Control-Allow-Origin")
			r.Header.Del("Location")
			r.Header.Set("Cache-Control", "no-store")
			return nil
		},
	}
	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("Referrer-Policy", "no-referrer")
		w.Header().Set("X-Frame-Options", "DENY")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		if r.Host != host || !strings.HasPrefix(r.URL.Path, prefix) || strings.Contains(r.URL.Path, "..") || strings.Contains(r.URL.Path, "\\") {
			http.NotFound(w, r)
			return
		}
		o := r.Header.Get("Origin")
		if (o != "" && o != origin) || ((r.Method != "GET" || r.Header.Get("Upgrade") != "") && o != origin) {
			http.Error(w, "origin", 403)
			return
		}
		touched.Store(time.Now().Unix())
		r.URL.Path = "/" + strings.TrimPrefix(r.URL.Path, prefix)
		r.URL.RawPath = ""
		if r.URL.Path == "/state" {
			mu.Lock()
			active := session != ""
			mu.Unlock()
			w.Header().Set("Content-Type", "application/json")
			fmt.Fprintf(w, `{"active":%t}`, active)
			return
		}
		if strings.HasPrefix(r.URL.Path, "/api/") {
			if qa || test {
				http.Error(w, `{"error":"local test"}`, 503)
				return
			}
			if r.Method != "GET" && r.Method != "POST" && r.Method != "DELETE" {
				http.Error(w, "method", 405)
				return
			}
			if r.Header.Get("Upgrade") != "" && (r.URL.Path != "/api/chat/live" && r.URL.Path != "/api/visits/live") {
				http.NotFound(w, r)
				return
			}
			if r.Method != "GET" {
				r.Body = http.MaxBytesReader(w, r.Body, 12<<20)
			}
			proxy.ServeHTTP(w, r)
			return
		}
		if r.Method != "GET" || (r.URL.Path != "/" && strings.HasSuffix(r.URL.Path, "/")) {
			http.NotFound(w, r)
			return
		}
		if strings.HasSuffix(r.URL.Path, ".js") {
			w.Header().Set("Content-Type", "application/javascript")
		}
		files.ServeHTTP(w, r)
	})
	srv := &http.Server{Handler: handler, ReadHeaderTimeout: 10 * time.Second, IdleTimeout: 45 * time.Second}
	go srv.Serve(listener)
	defer srv.Close()
	if test {
		for _, p := range []string{"", "main.dart.js", "assets/assets/epodnesoci-logo.png", "state"} {
			c := http.Client{Timeout: 15 * time.Second, Transport: &http.Transport{}}
			res, e := c.Get(start + p)
			if e != nil || res.StatusCode != 200 {
				os.Exit(11)
			}
			n, e := io.Copy(io.Discard, res.Body)
			res.Body.Close()
			if e != nil || n == 0 || (p == "main.dart.js" && n < 100000) {
				os.Exit(12)
			}
		}
		if runtime.GOARCH == "386" {
			os.Exit(32)
		}
		os.Exit(64)
	}
	if qa {
		if err := os.WriteFile("qa-url.txt", []byte(start), 0600); err != nil {
			os.Exit(10)
		}
	} else {
		openBrowser(start)
	}
	for time.Now().Unix()-touched.Load() < 300 {
		time.Sleep(15 * time.Second)
	}
}
