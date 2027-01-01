package main

import (
	"errors"
	"fmt"
	"os"
)

// The decoder consumes the same bytes as the TLS peer. Only the profiled
// invocation receives a path. Retire the input before publishing a receipt.
func withProfileFixture(rows []byte, measure func(string) (any, error)) (receipt any, err error) {
	file, err := os.CreateTemp(".", "row-profile-*.tds")
	if err != nil {
		return nil, fmt.Errorf("create profile input: %w", err)
	}
	defer func() {
		if removeErr := os.Remove(file.Name()); removeErr != nil {
			receipt = nil
			err = errors.Join(err, fmt.Errorf("retire profile input: %w", removeErr))
		}
	}()

	_, writeErr := file.Write(rows)
	if err := errors.Join(writeErr, file.Close()); err != nil {
		return nil, fmt.Errorf("write profile input: %w", err)
	}
	return measure(file.Name())
}
