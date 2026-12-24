# An API key for the inbound API window (/api/v1). External apps and AIs
# connect to this system with a key; the key identifies exactly one tenant
# and every API query is scoped to that tenant.
#
# The plain token is generated once at issuance and never shown on screen:
# the issuer gets an AI連携URL (ConnectLink) to hand to their AI instead,
# and the plain token only appears inside that link's body for a short
# window (24h from issuance, 30min after first open), then it is erased.
# Only its SHA256 digest (and a short prefix for display in lists) is
# stored on the key itself.
class ApiKey < ApplicationRecord
  SCOPES = %w[read write].freeze
  TOKEN_PREFIX = "ivk_".freeze
  # How much of the plain token is kept for display in key lists.
  DISPLAY_PREFIX_LENGTH = 12

  enum :status, {
    active: "active",
    revoked: "revoked"
  }

  belongs_to :tenant
  has_many :connect_links, dependent: :destroy

  validates :name, presence: true
  validates :token_digest, presence: true, uniqueness: true
  validates :prefix, presence: true
  validate :scopes_are_known

  # Issues a new key and returns [key, plain_token]. The plain token is only
  # available here; it cannot be recovered later.
  def self.issue(tenant:, name:, scopes:)
    plain_token = "#{TOKEN_PREFIX}#{SecureRandom.urlsafe_base64(32)}"
    key = create!(
      tenant: tenant,
      name: name,
      scopes: Array(scopes).map(&:to_s) & SCOPES,
      token_digest: digest(plain_token),
      prefix: plain_token.first(DISPLAY_PREFIX_LENGTH)
    )
    [ key, plain_token ]
  end

  # Finds the active key for a plain token, or nil. Revoked keys and unknown
  # tokens both come back nil so callers can answer a plain 401.
  def self.authenticate(plain_token)
    return nil if plain_token.blank?

    active.find_by(token_digest: digest(plain_token))
  end

  def self.digest(plain_token)
    Digest::SHA256.hexdigest(plain_token)
  end

  def allows?(scope)
    scopes.include?(scope.to_s)
  end

  def read?
    allows?(:read)
  end

  def write?
    allows?(:write)
  end

  def revoke!
    update!(status: :revoked)
  end

  # Records API usage without writing on every single request.
  def touch_last_used!
    return if last_used_at.present? && last_used_at > 1.minute.ago

    update_column(:last_used_at, Time.current)
  end

  private

  def scopes_are_known
    unknown = Array(scopes).map(&:to_s) - SCOPES
    errors.add(:scopes, :inclusion) if unknown.any?
  end
end
