package main

import (
	"syscall"
	"unsafe"
)

func openBrowser(url string) {
	open := syscall.NewLazyDLL("shell32.dll").NewProc("ShellExecuteW")
	value, _ := syscall.UTF16PtrFromString(url)
	code, _, _ := open.Call(0, 0, uintptr(unsafe.Pointer(value)), 0, 0, 1)
	if code <= 32 {
		text, _ := syscall.UTF16PtrFromString("Потребен е стандарден веб-прелистувач. / A default browser is required.")
		syscall.NewLazyDLL("user32.dll").NewProc("MessageBoxW").Call(0, uintptr(unsafe.Pointer(text)), 0, 16)
		syscall.Exit(1)
	}
}
