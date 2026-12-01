package nswitch

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"log"
	"os"
	"path/filepath"
	"regexp"

	"nsonline/internal/providers"
	"nsonline/internal/providers/nswitch/auth"
	"nsonline/internal/providers/nswitch/coral"
	"nsonline/internal/providers/nswitch/znca"
)

// Store is nso-auth.json. It gives access to the account: keep it out of git.
// The JSON names are the file format of every existing install: never rename them.
type Store struct {
	SessionToken     string              `json:"session_token"`
	Account          *auth.AccountTokens `json:"account,omitempty"`
	Coral            *coral.Tokens       `json:"coral,omitempty"`
	CoralUserID      int64               `json:"coral_user_id,omitempty"`
	FriendCode       string              `json:"friend_code,omitempty"`
	Znca             *znca.Token         `json:"znca,omitempty"`
	Profile          *auth.Profile       `json:"profile,omitempty"`
	ThirdPartyAck    bool                `json:"third_party_ack,omitempty"`
	ThirdPartyAckURL string              `json:"third_party_ack_url,omitempty"`
	// SessionExpired: Nintendo rejected the session token (invalid_grant), so it was
	// deleted. Cleared by the next login. Lets the app tell "expired" from "never logged in".
	SessionExpired bool `json:"session_expired,omitempty"`

	path string
}

// EmptyStore is a logged-out store that saves to path.
func EmptyStore(path string) *Store { return &Store{path: path} }

func LoadStore(path string) (*Store, error) {
	s := &Store{path: path}

	b, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		return s, nil
	}
	if err != nil {
		return nil, err
	}
	if len(bytes.TrimSpace(b)) == 0 {
		// interrupted first write (disk full, power cut): nothing to keep
		return s, nil
	}

	if err := json.Unmarshal(b, s); err != nil {
		return recoverStore(path, b, err)
	}
	return s, nil
}

// recoverStore keeps what a damaged file still holds: the session token alone
// is enough to rebuild every other token, so the user does not have to log in
// again. The damaged file is kept aside for a bug report.
func recoverStore(path string, b []byte, cause error) (*Store, error) {
	s := &Store{path: path}

	var fields map[string]json.RawMessage
	if json.Unmarshal(b, &fields) == nil {
		// valid JSON, one field of the wrong shape: keep the plain ones, drop
		// the derived tokens (rebuilt on the next poll)
		_ = json.Unmarshal(fields["session_token"], &s.SessionToken)
		_ = json.Unmarshal(fields["friend_code"], &s.FriendCode)
		_ = json.Unmarshal(fields["third_party_ack"], &s.ThirdPartyAck)
		_ = json.Unmarshal(fields["third_party_ack_url"], &s.ThirdPartyAckURL)
		_ = json.Unmarshal(fields["session_expired"], &s.SessionExpired)
	} else {
		// truncated or garbled file: read what is still intact (the token is a JWT)
		if m := sessionTokenRe.FindSubmatch(b); m != nil {
			s.SessionToken = string(m[1])
		}
		if m := ackURLRe.FindSubmatch(b); m != nil {
			s.ThirdPartyAck, s.ThirdPartyAckURL = true, string(m[1])
		}
	}

	log.Printf("%s: unreadable token cache (%v): kept the session token (%t), the rest is rebuilt; damaged copy in %s.corrupt",
		filepath.Base(path), cause, s.SessionToken != "", filepath.Base(path))
	if err := os.WriteFile(path+".corrupt", b, 0o600); err != nil {
		log.Printf("%s: could not keep the damaged copy: %v", filepath.Base(path), err)
	}
	if err := s.Save(); err != nil {
		return nil, fmt.Errorf("rewrite damaged token cache: %w", err)
	}
	return s, nil
}

var (
	sessionTokenRe = regexp.MustCompile(`"session_token"\s*:\s*"([A-Za-z0-9._-]+)"`)
	ackURLRe       = regexp.MustCompile(`"third_party_ack_url"\s*:\s*"(https://[^"\\]+)"`)
)

func (s *Store) Path() string { return s.path }

func (s *Store) Save() error {
	b, err := json.MarshalIndent(s, "", "  ")
	if err != nil {
		return err
	}

	tmp, err := os.CreateTemp(filepath.Dir(s.path), ".nso-auth-*.tmp")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())

	if _, err := tmp.Write(b); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Sync(); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	return os.Rename(tmp.Name(), s.path)
}

// ResetSession drops every token derived from the previous session (znca tokens are bound to one user).
func (s *Store) ResetSession(sessionToken string) error {
	s.SessionToken, s.SessionExpired = sessionToken, false
	s.Account, s.Coral, s.Znca, s.Profile, s.CoralUserID = nil, nil, nil, nil, 0
	s.FriendCode = ""
	return s.Save()
}

// AckedFor: a consent given before URLs were recorded covers the default public service only.
func (s *Store) AckedFor(url string) bool {
	if s.ThirdPartyAckURL != "" {
		return s.ThirdPartyAckURL == url
	}
	return s.ThirdPartyAck && url == znca.DefaultURL
}

func (s *Store) AckThirdParty(url string) {
	s.ThirdPartyAck, s.ThirdPartyAckURL = true, url
}

func (s *Store) Tokens() (providers.TokenStatus, providers.Observer) {
	ts := providers.TokenStatus{Session: s.SessionToken != "", SessionExpired: s.expired(), ThirdPartyAck: s.ThirdPartyAck}
	if s.Account != nil {
		t := s.Account.ExpiresAt
		ts.AccountExpiresAt = &t
	}
	if s.Coral != nil {
		t := s.Coral.ExpiresAt
		ts.CoralExpiresAt = &t
	}
	if s.Znca != nil {
		t := s.Znca.ExpiresAt
		ts.ZncaExpiresAt = &t
	}
	return ts, s.Observer()
}

func (s *Store) Observer() providers.Observer {
	obs := providers.Observer{Connected: s.SessionToken != "", Expired: s.expired(), FriendCode: s.FriendCode}
	if s.Coral != nil {
		obs.Name, obs.NsaID = s.Coral.Name, s.Coral.NsaID
	}
	return obs
}

func (s *Store) expired() bool { return s.SessionExpired && s.SessionToken == "" }

// SamePath: two sessions must never share one token file.
func SamePath(a, b string) bool {
	if fa, err := os.Stat(a); err == nil {
		if fb, err := os.Stat(b); err == nil {
			return os.SameFile(fa, fb)
		}
	}

	absA, errA := filepath.Abs(a)
	absB, errB := filepath.Abs(b)
	return errA == nil && errB == nil && absA == absB
}
