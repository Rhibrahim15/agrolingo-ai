package middleware

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/labstack/echo/v4"
)

func TestConcurrencyLimitRejectsWhenCapacityIsFull(t *testing.T) {
	e := echo.New()
	block := make(chan struct{})
	entered := make(chan struct{})
	limited := ConcurrencyLimit(1)(func(c echo.Context) error {
		close(entered)
		<-block
		return c.NoContent(http.StatusOK)
	})

	firstRecorder := httptest.NewRecorder()
	firstContext := e.NewContext(httptest.NewRequest(http.MethodGet, "/", nil), firstRecorder)
	firstDone := make(chan error, 1)
	go func() {
		firstDone <- limited(firstContext)
	}()
	<-entered

	secondRecorder := httptest.NewRecorder()
	secondContext := e.NewContext(httptest.NewRequest(http.MethodGet, "/", nil), secondRecorder)
	if err := limited(secondContext); err != nil {
		t.Fatalf("unexpected middleware error: %v", err)
	}
	if secondRecorder.Code != http.StatusServiceUnavailable {
		t.Fatalf("expected status %d, got %d", http.StatusServiceUnavailable, secondRecorder.Code)
	}
	if secondRecorder.Header().Get("Retry-After") != "5" {
		t.Fatal("expected Retry-After header to be set")
	}

	close(block)
	if err := <-firstDone; err != nil {
		t.Fatalf("first request failed: %v", err)
	}
}

func TestConcurrencyLimitNormalizesInvalidCapacity(t *testing.T) {
	e := echo.New()
	limited := ConcurrencyLimit(0)(func(c echo.Context) error {
		return c.NoContent(http.StatusOK)
	})
	recorder := httptest.NewRecorder()
	context := e.NewContext(httptest.NewRequest(http.MethodGet, "/", nil), recorder)
	if err := limited(context); err != nil {
		t.Fatalf("unexpected middleware error: %v", err)
	}
	if recorder.Code != http.StatusOK {
		t.Fatalf("expected status %d, got %d", http.StatusOK, recorder.Code)
	}
}
