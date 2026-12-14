# frozen_string_literal: true

require_relative '../support/mldsa_support'

RSpec.describe Stytch::MLDSA44 do
  describe 'the shared fixture tokens' do
    let(:project_id) { MLDSASpecSupport::FIXTURES['project_id'] }

    def authenticate(token, cache)
      Stytch::M2M.new(FixtureConnection.new([]), project_id, false, cache).authenticate_token_local(token)
    end

    def expect_outcome(name, outcome, result)
      case outcome
      when 'ok' then expect(result.call['sub']).to start_with('m2m-client-test')
      when 'expired' then expect(&result).to raise_error(Stytch::JWTExpiredSignatureError)
      when 'bad_claims'
        expected = name.include?('aud') ? Stytch::JWTInvalidAudienceError : Stytch::JWTInvalidIssuerError
        expect(&result).to raise_error(expected)
      when 'bad_signature' then expect(&result).to raise_error(JWT::VerificationError)
      when 'unknown_kid' then expect(&result).to raise_error(Stytch::JWTKeyNotFoundError)
      when 'reject' then expect(&result).to raise_error(JWT::DecodeError)
      else raise "unknown fixture outcome #{outcome}"
      end
    end

    MLDSASpecSupport::FIXTURES['tokens'].sort.each do |name, fixture|
      context "with #{name}" do
        include_context 'with an ML-DSA-44 runtime' if MLDSASpecSupport.header_alg(fixture['token']) == 'ML-DSA-44'

        it "gives #{fixture['expect']} with keys fetched from the API" do
          connection = FixtureConnection.new(MLDSASpecSupport.jwks)
          cache = Stytch::JWKSCache.new(connection, project_id)
          expect_outcome(name, fixture['expect'], -> { authenticate(fixture['token'], cache) })
        end

        it "gives #{fixture['expect']} with keys passed to the constructor" do
          cache = Stytch::JWKSCache.new(FixtureConnection.new([]), project_id, MLDSASpecSupport.jwks)
          expect_outcome(name, fixture['expect'], -> { authenticate(fixture['token'], cache) })
        end
      end
    end
  end

  describe 'claim checks' do
    include_context 'with test signing keys'

    let(:m2m) { Stytch::M2M.new(connection, project_id, false, jwks_cache) }

    {
      'accepts a valid token' => [{}, {}, nil],
      'accepts an aud string' => [->(c) { { 'aud' => c.project_id } }, {}, nil],
      'accepts the base URL issuer' => [{ 'iss' => 'https://test.stytch.com' }, {}, nil],
      'accepts a not-yet-valid token within clock_tolerance_seconds' => [->(c) { { 'nbf' => c.now + 5 } }, { clock_tolerance_seconds: 30 }, nil],
      'accepts a token younger than max_token_age' => [->(c) { { 'iat' => c.now - 30 } }, { max_token_age: 60 }, nil],
      'rejects an expired token' => [->(c) { { 'exp' => c.now - 10 } }, {}, Stytch::JWTExpiredSignatureError],
      'rejects a not-yet-valid token' => [->(c) { { 'nbf' => c.now + 60 } }, {}, JWT::ImmatureSignature],
      'rejects a wrong issuer' => [{ 'iss' => 'stytch.com/project-test-other' }, {}, Stytch::JWTInvalidIssuerError],
      'rejects a wrong audience' => [{ 'aud' => ['project-test-other'] }, {}, Stytch::JWTInvalidAudienceError],
      'rejects a token older than max_token_age' => [->(c) { { 'iat' => c.now - 120 } }, { max_token_age: 60 }, Stytch::JWTExpiredError]
    }.each do |description, (overrides, options, error)|
      %w[RS256 ML-DSA-44].each do |alg|
        context "with #{alg}" do
          include_context 'with an ML-DSA-44 runtime' if alg == 'ML-DSA-44'

          it description do
            claim_overrides = overrides.respond_to?(:call) ? overrides.call(self) : overrides
            result = -> { m2m.authenticate_token(access_token: sign(claims(claim_overrides), alg), **options) }
            if error
              expect(&result).to raise_error(error)
            else
              expect(result.call['client_id']).to eq('m2m-client-test')
            end
          end
        end
      end
    end
  end

  describe 'every local verification method' do
    include_context 'with test signing keys'
    include_context 'with an ML-DSA-44 runtime'

    let(:organization_claim) { { 'https://stytch.com/organization' => { 'organization_id' => 'organization-id' } } }

    it 'verifies an ML-DSA-44 session JWT' do
      sessions = Stytch::Sessions.new(connection, project_id, jwks_cache, policy_cache)
      expect(sessions.authenticate_jwt_local(sign(session_claims, 'ML-DSA-44'))['session']['user_id']).to eq('m2m-client-test')
    end

    it 'applies max_token_age_seconds to an ML-DSA-44 session JWT' do
      sessions = Stytch::Sessions.new(connection, project_id, jwks_cache, policy_cache)
      expect(sessions.authenticate_jwt_local(sign(session_claims('iat' => now - 120), 'ML-DSA-44'), max_token_age_seconds: 60)).to be_nil
    end

    it 'verifies an ML-DSA-44 B2B session JWT' do
      sessions = StytchB2B::Sessions.new(connection, project_id, jwks_cache, policy_cache)
      token = sign(session_claims(organization_claim), 'ML-DSA-44')
      expect(sessions.authenticate_jwt_local(token)['member_session']['member_id']).to eq('m2m-client-test')
    end

    it 'verifies an ML-DSA-44 access token' do
      idp = Stytch::IDP.new(connection, project_id, jwks_cache, policy_cache)
      expect(idp.introspect_access_token_local(access_token: sign(claims, 'ML-DSA-44'))['subject']).to eq('m2m-client-test')
    end

    it 'verifies an ML-DSA-44 B2B access token' do
      idp = StytchB2B::IDP.new(connection, project_id, jwks_cache, policy_cache)
      result = idp.introspect_access_token_local(access_token: sign(claims(organization_claim), 'ML-DSA-44'))
      expect(result['organization_claim']).to eq({ 'organization_id' => 'organization-id' })
    end

    it 'returns nil from access token introspection for a bad signature' do
      idp = Stytch::IDP.new(connection, project_id, jwks_cache, policy_cache)
      token = sign(claims, 'ML-DSA-44').sub(/.\z/) { |c| c == 'A' ? 'B' : 'A' }
      expect(idp.introspect_access_token_local(access_token: token)).to be_nil
    end
  end

  describe '#verify' do
    include_context 'with an ML-DSA-44 runtime'

    it 'rejects a key that is not an ML-DSA-44 public key' do
      rsa = OpenSSL::PKey.read(MLDSASpecSupport::FIXTURES['private_keys']['rsa_pkcs8_pem'])
      expect do
        described_class.new.verify(data: 'data', signature: 'signature', verification_key: rsa.public_key)
      end.to raise_error(JWT::VerificationError, /needs an ML-DSA-44 public key/)
    end
  end

  describe 'on a Ruby whose OpenSSL has no ML-DSA' do
    include_context 'with test signing keys'

    let(:m2m) { Stytch::M2M.new(connection, project_id, false, jwks_cache) }
    let(:valid_mldsa) { MLDSASpecSupport::FIXTURES['tokens']['valid_mldsa']['token'] }
    let(:valid_rs256) { MLDSASpecSupport::FIXTURES['tokens']['valid_rs256']['token'] }

    context 'when simulated' do
      before do
        allow(OpenSSL::PKey).to receive(:read).and_wrap_original do |original, der, *rest|
          raise OpenSSL::PKey::PKeyError, 'unsupported algorithm' if der.start_with?(Stytch::MLDSA::SPKI_PREFIX)

          original.call(der, *rest)
        end
      end

      it 'raises MLDSAUnsupportedError for an ML-DSA-44 token' do
        expect { m2m.authenticate_token_local(valid_mldsa) }.to raise_error(Stytch::MLDSAUnsupportedError, /OpenSSL 3\.5/)
      end

      it 'raises MLDSAUnsupportedError from access token introspection' do
        idp = Stytch::IDP.new(connection, project_id, jwks_cache, policy_cache)
        expect { idp.introspect_access_token_local(access_token: valid_mldsa) }.to raise_error(Stytch::MLDSAUnsupportedError)
      end

      it 'still verifies an RS256 token' do
        expect(m2m.authenticate_token_local(valid_rs256)['sub']).to start_with('m2m-client-test')
      end
    end

    it 'raises MLDSAUnsupportedError on this Ruby' do
      skip 'this Ruby supports ML-DSA-44' if MLDSASpecSupport.runtime_supported?

      expect { m2m.authenticate_token_local(valid_mldsa) }.to raise_error(Stytch::MLDSAUnsupportedError)
    end
  end
end
