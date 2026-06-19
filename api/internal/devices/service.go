package devices

import (
	"context"
	"errors"

	"github.com/google/uuid"

	"github.com/diverse-chat/api/internal/store"
)

var ErrNotFound = errors.New("device not found")

// Service manages linked devices for an account.
type Service interface {
	List(ctx context.Context, accountID uuid.UUID) ([]*store.Device, error)
	Link(ctx context.Context, accountID uuid.UUID, name string, identityKey []byte) (*store.Device, error)
	Unlink(ctx context.Context, accountID uuid.UUID, deviceID int) error
}

type service struct {
	devices store.DeviceStore
}

func New(devices store.DeviceStore) Service {
	return &service{devices: devices}
}

func (s *service) List(ctx context.Context, accountID uuid.UUID) ([]*store.Device, error) {
	return s.devices.GetDevices(ctx, accountID)
}

func (s *service) Link(ctx context.Context, accountID uuid.UUID, name string, identityKey []byte) (*store.Device, error) {
	return s.devices.CreateDevice(ctx, accountID, name, identityKey)
}

func (s *service) Unlink(ctx context.Context, accountID uuid.UUID, deviceID int) error {
	if err := s.devices.DeleteDevice(ctx, accountID, deviceID); errors.Is(err, store.ErrNotFound) {
		return ErrNotFound
	} else {
		return err
	}
}
