# frozen_string_literal: true

require_relative '../support/mldsa_support'

RSpec.describe Stytch::JWKSCache do
  let(:project_id) { MLDSASpecSupport::FIXTURES['project_id'] }
  let(:akp_kid) { MLDSASpecSupport.jwk('AKP')['kid'] }

  describe '#mldsa_key' do
    include_context 'with an ML-DSA-44 runtime'

    it 'uses the AKP keys passed to the constructor without fetching' do
      connection = FixtureConnection.new([])
      cache = described_class.new(connection, project_id, MLDSASpecSupport.jwks)

      expect(Stytch::MLDSA.public_key?(cache.mldsa_key(akp_kid))).to be(true)
      expect(connection.fetches).to eq(0)
    end

    it 'accepts symbol keys passed to the constructor' do
      jwks = MLDSASpecSupport.jwks.map { |key| key.transform_keys(&:to_sym) }
      cache = described_class.new(FixtureConnection.new([]), project_id, jwks)

      expect(Stytch::MLDSA.public_key?(cache.mldsa_key(akp_kid))).to be(true)
    end

    it 'uses the AKP keys fetched from the API' do
      connection = FixtureConnection.new(MLDSASpecSupport.jwks)
      cache = described_class.new(connection, project_id)

      expect(Stytch::MLDSA.public_key?(cache.mldsa_key(akp_kid))).to be(true)
      expect(connection.fetches).to eq(1)
    end

    it 'ignores AKP keys with an empty pub, RSA keys and unknown key types' do
      cache = described_class.new(FixtureConnection.new([]), project_id, MLDSASpecSupport.jwks)

      MLDSASpecSupport.jwks.reject { |key| key['kid'] == akp_kid }.each do |key|
        expect(cache.mldsa_key(key['kid'])).to be_nil
      end
    end

    it 'does not give the jwt gem loader any AKP key' do
      cache = described_class.new(FixtureConnection.new([]), project_id, MLDSASpecSupport.jwks)

      expect(cache.loader.call({})[:keys].map { |key| key['kty'] }).to eq(['RSA'])
    end

    it 'does not refetch for an unknown kid while the cache is fresh' do
      connection = FixtureConnection.new(MLDSASpecSupport.jwks)
      cache = described_class.new(connection, project_id)

      expect(cache.mldsa_key('jwk-test-missing')).to be_nil
      expect(connection.fetches).to eq(1)
    end

    it 'refetches once for an unknown kid when the cache is stale, and finds a newly published key' do
      connection = FixtureConnection.new(MLDSASpecSupport.jwks.reject { |key| key['kid'] == akp_kid })
      cache = described_class.new(connection, project_id)
      expect(cache.mldsa_key(akp_kid)).to be_nil

      cache.instance_variable_set(:@cache_last_update, Time.now.to_i - 400)
      connection.keys = MLDSASpecSupport.jwks

      expect(Stytch::MLDSA.public_key?(cache.mldsa_key(akp_kid))).to be(true)
      expect(connection.fetches).to eq(2)
    end

    it 'drops a key that the refetch no longer returns' do
      connection = FixtureConnection.new(MLDSASpecSupport.jwks)
      cache = described_class.new(connection, project_id)
      cache.mldsa_key(akp_kid)

      cache.instance_variable_set(:@cache_last_update, Time.now.to_i - 400)
      connection.keys = []
      cache.mldsa_key('jwk-test-missing')

      expect(cache.mldsa_key(akp_kid)).to be_nil
    end
  end
end
