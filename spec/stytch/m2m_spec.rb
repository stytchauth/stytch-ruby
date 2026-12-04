# frozen_string_literal: true

RSpec.describe Stytch::M2M do
  let(:jwks_cache) { instance_double('Stytch::JWKSCache') }
  let(:m2m) { Stytch::M2M.new(nil, '', false, jwks_cache) }

  it 'handles basic m2m auth' do
    has = ['read:user', 'write:user']
    needs = ['read:user']

    res = m2m.perform_authorization_check(has_scopes: has, required_scopes: needs)
    expect(res).to eq(true)
  end

  it 'handles multiple required scopes' do
    has = ['read:users', 'write:users', 'read:books']
    needs = ['read:users', 'read:books']

    res = m2m.perform_authorization_check(has_scopes: has, required_scopes: needs)
    expect(res).to eq(true)
  end

  it 'handles simple scopes' do
    has = %w[read_users write_users]
    needs = ['read_users']

    res = m2m.perform_authorization_check(has_scopes: has, required_scopes: needs)
    expect(res).to eq(true)
  end

  it 'handles wildcard resources' do
    has = ['read:*', 'write:*']
    needs = ['read:users']

    res = m2m.perform_authorization_check(has_scopes: has, required_scopes: needs)
    expect(res).to eq(true)
  end

  it 'raises an exception for missing scopes' do
    has = ['read:users']
    needs = ['write:users']

    res = m2m.perform_authorization_check(has_scopes: has, required_scopes: needs)
    expect(res).to eq(false)
  end

  it 'raises an exception for missing scopes with wildcards' do
    has = ['read:users', 'write:*']
    needs = ['delete:books']

    res = m2m.perform_authorization_check(has_scopes: has, required_scopes: needs)
    expect(res).to eq(false)
  end

  it 'has simple scope and wants specific scope' do
    has = ['read']
    needs = ['read:users']

    res = m2m.perform_authorization_check(has_scopes: has, required_scopes: needs)
    expect(res).to eq(false)
  end

  it 'has specific scope and wants simple scope' do
    has = ['read:users']
    needs = ['read']

    res = m2m.perform_authorization_check(has_scopes: has, required_scopes: needs)
    expect(res).to eq(false)
  end

  describe '#authenticate_token' do
    let(:project_id) { 'project-test-123' }
    let(:connection) { instance_double('Faraday::Connection', url_prefix: URI('https://test.stytch.com/')) }
    let(:rsa_key) { OpenSSL::PKey::RSA.generate(2048) }
    let(:jwk) { JWT::JWK.new(rsa_key, 'test-kid') }
    let(:loader) { ->(_options) { { keys: [jwk.export] } } }
    let(:jwks_cache) { instance_double('Stytch::JWKSCache', loader: loader) }
    let(:m2m) { Stytch::M2M.new(connection, project_id, false, jwks_cache) }
    let(:base_claims) do
      {
        'iss' => "stytch.com/#{project_id}",
        'aud' => project_id,
        'sub' => 'm2m-client-test-123',
        'iat' => Time.now.to_i,
        'nbf' => Time.now.to_i,
        'exp' => Time.now.to_i + 300,
        'scope' => 'read:users'
      }
    end

    def sign(claims)
      JWT.encode(claims, rsa_key, 'RS256', { kid: 'test-kid' })
    end

    it 'accepts a normal M2M token' do
      resp = m2m.authenticate_token(access_token: sign(base_claims), required_scopes: ['read:users'])
      expect(resp['scopes']).to eq(['read:users'])
      expect(resp['client_id']).to eq('m2m-client-test-123')
    end

    it 'rejects a session JWT carrying a scope claim' do
      claims = base_claims.merge('https://stytch.com/session' => { 'id' => 'session-test-123' })
      expect { m2m.authenticate_token(access_token: sign(claims)) }.to raise_error(Stytch::JWTNotM2MTokenError)
    end

    it 'rejects a session JWT in authenticate_token_local' do
      claims = base_claims.merge('https://stytch.com/session' => { 'id' => 'session-test-123' })
      expect { m2m.authenticate_token_local(sign(claims)) }.to raise_error(Stytch::JWTNotM2MTokenError)
    end
  end
end
