# frozen_string_literal: true

RSpec.shared_context 'with signed JWTs' do
  let(:project_id) { 'project-test-00000000-0000-0000-0000-000000000000' }
  let(:connection) { Struct.new(:url_prefix).new('https://test.stytch.com') }
  let(:jwks_cache) { Stytch::JWKSCache.new(connection, project_id) }
  let(:policy_cache) { Stytch::PolicyCache.new(rbac_client: Stytch::RBAC.new(connection)) }
  let(:kid) { 'jwk-test-00000000-0000-0000-0000-000000000000' }
  let(:jwk) { JWT::JWK.new(OpenSSL::PKey::RSA.new(2048), kid) }
  let(:issued_at) { Time.now.to_i - 60 }

  before do
    allow(jwks_cache).to receive(:loader).and_return(->(_options) { { 'keys' => [jwk.export] } })
  end

  def encode(claims)
    JWT.encode(claims, jwk.keypair, 'RS256', { kid: kid })
  end

  def base_claims
    {
      'sub' => 'subject',
      'iat' => issued_at,
      'nbf' => issued_at,
      'exp' => issued_at + 3600,
      'iss' => "stytch.com/#{project_id}",
      'aud' => [project_id]
    }
  end

  def session_claims
    stamp = Time.at(issued_at).utc.iso8601
    base_claims.merge(
      'https://stytch.com/session' => {
        'id' => 'session-id',
        'started_at' => stamp,
        'last_accessed_at' => stamp,
        'expires_at' => Time.at(issued_at + 3600).utc.iso8601,
        'attributes' => {},
        'authentication_factors' => []
      }
    )
  end
end

RSpec.describe Stytch do
  describe Stytch::Sessions do
    include_context 'with signed JWTs'

    let(:sessions) { Stytch::Sessions.new(connection, project_id, jwks_cache, policy_cache) }

    it 'rejects a token older than max_token_age_seconds' do
      expect(sessions.authenticate_jwt_local(encode(session_claims), max_token_age_seconds: 30)).to be_nil
    end

    it 'accepts a token younger than max_token_age_seconds' do
      expect(sessions.authenticate_jwt_local(encode(session_claims), max_token_age_seconds: 120)).not_to be_nil
    end
  end

  describe StytchB2B::Sessions do
    include_context 'with signed JWTs'

    let(:sessions) { StytchB2B::Sessions.new(connection, project_id, jwks_cache, policy_cache) }
    let(:claims) do
      session_claims.merge('https://stytch.com/organization' => { 'organization_id' => 'organization-id' })
    end

    it 'rejects a token older than max_token_age_seconds' do
      expect(sessions.authenticate_jwt_local(encode(claims), max_token_age_seconds: 30)).to be_nil
    end

    it 'accepts a token younger than max_token_age_seconds' do
      expect(sessions.authenticate_jwt_local(encode(claims), max_token_age_seconds: 120)).not_to be_nil
    end
  end

  describe Stytch::M2M do
    include_context 'with signed JWTs'

    let(:m2m) { Stytch::M2M.new(connection, project_id, false, jwks_cache) }
    let(:token) { encode(base_claims.merge('scope' => 'read:users')) }

    it 'rejects a token older than max_token_age' do
      expect { m2m.authenticate_token(access_token: token, max_token_age: 30) }.to raise_error(Stytch::JWTExpiredError)
    end

    it 'accepts a token younger than max_token_age' do
      expect { m2m.authenticate_token(access_token: token, max_token_age: 120) }.not_to raise_error
    end
  end
end
