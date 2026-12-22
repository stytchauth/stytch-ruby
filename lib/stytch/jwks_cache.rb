# frozen_string_literal: true

require_relative 'errors'
require_relative 'jwt_verifier'
require_relative 'mldsa'
require_relative 'request_helper'

module Stytch
  # JWKSCache handles caching and refreshing of JSON Web Key Sets (JWKS)
  # for JWT signature verification. It can be initialized with pre-cached
  # keys or will fetch them on-demand from the Stytch API.
  class JWKSCache
    include Stytch::RequestHelper

    CACHE_EXPIRY_SECONDS = 300 # 5 minutes

    def initialize(connection, project_id, jwks = nil, is_b2b_client: false)
      @connection = connection
      @project_id = project_id
      @is_b2b_client = is_b2b_client
      @cache_last_update = 0
      @mldsa_keys = {}

      # If jwks are provided during initialization, use them directly
      store(jwks) if jwks
    end

    # Returns a lambda suitable for use with JWT.decode
    def loader
      lambda do |options|
        @cached_keys = nil if options[:invalidate] && @cache_last_update < Time.now.to_i - CACHE_EXPIRY_SECONDS
        @cached_keys ||= store(get_jwks(project_id: @project_id)['keys'])
      end
    end

    # Returns nil for an unknown kid, after the same refresh that the loader does.
    def mldsa_key(kid)
      loader.call({})
      key = @mldsa_keys.fetch(kid) do
        loader.call({ invalidate: true })
        @mldsa_keys[kid]
      end
      raise MLDSAUnsupportedError if key == :unsupported

      key
    end

    # Fetches JWKS from the Stytch API using the appropriate endpoint
    def get_jwks(project_id:)
      endpoint = if @is_b2b_client
                   "/v1/b2b/sessions/jwks/#{encode_path_param(project_id)}"
                 else
                   "/v1/sessions/jwks/#{encode_path_param(project_id)}"
                 end

      get_request(endpoint, {})
    end

    private

    def store(keys)
      @cache_last_update = Time.now.to_i
      @mldsa_keys = mldsa_keys(keys)
      @cached_keys = { keys: usable_keys(keys) }
    end

    # The jwt gem's loader gets only the RSA keys, because some versions of the
    # gem raise an error for the whole set when it has a key type they do not support.
    def usable_keys(keys)
      keys.select { |key| field(key, 'kty') == 'RSA' }
    end

    # A kid maps to :unsupported when this Ruby's OpenSSL cannot load ML-DSA
    # keys, so that verification can say why it failed.
    def mldsa_keys(keys)
      keys.each_with_object({}) do |key, table|
        next unless field(key, 'kty') == 'AKP' && field(key, 'alg') == MLDSA::ALG

        begin
          table[field(key, 'kid')] = MLDSA.public_key(field(key, 'pub'))
        rescue ArgumentError
          next
        rescue MLDSAUnsupportedError
          table[field(key, 'kid')] = :unsupported
        end
      end
    end

    def field(key, name)
      key[name] || key[name.to_sym]
    end
  end
end
