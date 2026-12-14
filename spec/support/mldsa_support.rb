# frozen_string_literal: true

require 'base64'
require 'json'
require 'jwt'
require 'openssl'

module MLDSASpecSupport
  FIXTURES = JSON.parse(File.read(File.expand_path('../fixtures/mldsa44_fixtures.json', __dir__)))
  # PKCS#8 wrapper for a 32-byte ML-DSA-44 seed, because OpenSSL cannot build a private key from a raw seed.
  PKCS8_SEED_PREFIX = ['3034020100300b060960864801650304031104228020'].pack('H*').freeze

  module_function

  def jwks
    FIXTURES['jwks']['keys']
  end

  def jwk(kty)
    jwks.find { |key| key['kty'] == kty && key['pub'] != '' }
  end

  def runtime_supported?
    return @runtime_supported unless @runtime_supported.nil?

    @runtime_supported = begin
      Stytch::MLDSA.public_key(jwk('AKP')['pub'])
      true
    rescue Stytch::MLDSAUnsupportedError
      false
    end
  end

  def unsupported_reason
    "ML-DSA-44 needs Ruby linked against OpenSSL 3.5+, and this Ruby has #{OpenSSL::OPENSSL_LIBRARY_VERSION} (openssl gem #{OpenSSL::VERSION})"
  end

  def header_alg(token)
    JSON.parse(Base64.urlsafe_decode64(token.split('.').first))['alg']
  end
end

class FixtureConnection
  attr_reader :url_prefix, :fetches
  attr_accessor :keys

  def initialize(keys)
    @url_prefix = 'https://test.stytch.com'
    @keys = keys
    @fetches = 0
  end

  def get(_path, _params = nil, _headers = nil)
    @fetches += 1
    Struct.new(:body).new({ 'keys' => @keys })
  end
end

RSpec.shared_context 'with an ML-DSA-44 runtime' do
  before do
    next if MLDSASpecSupport.runtime_supported?
    raise "STYTCH_REQUIRE_MLDSA is set but #{MLDSASpecSupport.unsupported_reason}" if ENV['STYTCH_REQUIRE_MLDSA']

    skip MLDSASpecSupport.unsupported_reason
  end
end

RSpec.shared_context 'with test signing keys' do
  let(:project_id) { MLDSASpecSupport::FIXTURES['project_id'] }
  let(:connection) { FixtureConnection.new(MLDSASpecSupport.jwks) }
  let(:jwks_cache) { Stytch::JWKSCache.new(connection, project_id) }
  let(:policy_cache) { instance_double(Stytch::PolicyCache) }
  let(:now) { Time.now.to_i }

  def b64url(bytes)
    Base64.urlsafe_encode64(bytes, padding: false)
  end

  def sign(claims, alg)
    keys = MLDSASpecSupport::FIXTURES['private_keys']
    if alg == 'RS256'
      rsa = OpenSSL::PKey.read(keys['rsa_pkcs8_pem'])
      return JWT.encode(claims, rsa, 'RS256', { kid: MLDSASpecSupport.jwk('RSA')['kid'], typ: 'JWT' })
    end

    seed = Base64.urlsafe_decode64(keys['mldsa44_seed_b64url'])
    private_key = OpenSSL::PKey.read(MLDSASpecSupport::PKCS8_SEED_PREFIX + seed)
    header = { 'alg' => 'ML-DSA-44', 'kid' => MLDSASpecSupport.jwk('AKP')['kid'], 'typ' => 'JWT' }
    signing_input = "#{b64url(header.to_json)}.#{b64url(claims.to_json)}"
    "#{signing_input}.#{b64url(private_key.sign(nil, signing_input))}"
  end

  def claims(overrides = {})
    {
      'sub' => 'm2m-client-test',
      'scope' => 'read:users',
      'iat' => now,
      'nbf' => now,
      'exp' => now + 300,
      'iss' => "stytch.com/#{project_id}",
      'aud' => [project_id]
    }.merge(overrides)
  end

  def session_claims(overrides = {})
    stamp = Time.at(now).utc.iso8601
    claims(
      'https://stytch.com/session' => {
        'id' => 'session-id',
        'started_at' => stamp,
        'last_accessed_at' => stamp,
        'expires_at' => Time.at(now + 300).utc.iso8601,
        'attributes' => {},
        'authentication_factors' => []
      }
    ).merge(overrides)
  end
end
