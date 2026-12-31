package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"syscall"
	"unsafe"
)

func init() {
	startupError = func(reason string) {
		title, _ := syscall.UTF16PtrFromString("ЗДНП е-Поднесоци")
		text, _ := syscall.UTF16PtrFromString(reason)
		syscall.NewLazyDLL("user32.dll").NewProc("MessageBoxW").Call(0,
			uintptr(unsafe.Pointer(text)), uintptr(unsafe.Pointer(title)), 0x10010)
		os.Exit(1)
	}
}

// Run the bundled window directly. Never pass the private session URL to
// ShellExecute, an external browser, the command line or a shortcut.
func openBrowser(url string) {
	self, err := os.Executable()
	if err != nil {
		startupError("Не може да се пронајде инсталацијата. Инсталирајте ја апликацијата повторно.")
	}
	dir := filepath.Join(filepath.Dir(self), "desktop")
	cmd := exec.Command(filepath.Join(dir, "ZDNP-Window.exe"))
	cmd.Dir = dir
	cmd.Env = append(os.Environ(), "ZDNP_START="+url)
	if err := cmd.Run(); err != nil {
		startupError("Прозорецот на ЗДНП не може да се отвори или се затвори неочекувано. Проверете ја инсталацијата и Windows 7 SP1.\n\n" + err.Error())
	}
	// Closing the window ends the local server and the in-memory session.
	os.Exit(0)
}
