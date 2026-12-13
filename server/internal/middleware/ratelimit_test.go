package middleware

import (
	"testing"
	"time"
)

func TestCleanupExpiredRemovesOnlyExpiredWindows(t *testing.T) {
	now := time.Now()
	limiter := NewUserRateLimiter(15, 10*time.Minute)
	limiter.windows["expired"] = rateWindow{started: now.Add(-11 * time.Minute), count: 1}
	limiter.windows["active"] = rateWindow{started: now.Add(-time.Minute), count: 2}
	limiter.lastCleanup = now.Add(-rateLimitCleanupInterval)

	limiter.cleanupExpired(now)

	if _, ok := limiter.windows["expired"]; ok {
		t.Fatal("expected expired rate-limit entry to be removed")
	}
	if entry, ok := limiter.windows["active"]; !ok || entry.count != 2 {
		t.Fatal("expected active rate-limit entry to be retained")
	}
}

func TestCleanupExpiredIsThrottled(t *testing.T) {
	now := time.Now()
	limiter := NewUserRateLimiter(15, time.Minute)
	limiter.windows["expired"] = rateWindow{started: now.Add(-2 * time.Minute), count: 1}
	limiter.lastCleanup = now

	limiter.cleanupExpired(now.Add(10 * time.Second))

	if _, ok := limiter.windows["expired"]; !ok {
		t.Fatal("cleanup should not scan the map before the cleanup interval")
	}
}

func TestNewUserRateLimiterNormalizesInvalidConfiguration(t *testing.T) {
	limiter := NewUserRateLimiter(0, 0)
	if limiter.limit != 1 {
		t.Fatalf("expected minimum limit of 1, got %d", limiter.limit)
	}
	if limiter.window != time.Minute {
		t.Fatalf("expected default one-minute window, got %s", limiter.window)
	}
	if limiter.maxEntries != maxTrackedRateLimitUsers {
		t.Fatalf("expected bounded map size %d, got %d", maxTrackedRateLimitUsers, limiter.maxEntries)
	}
}
