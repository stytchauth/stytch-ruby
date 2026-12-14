# frozen_string_literal: true

require 'base64'
require 'json'
require 'jwt'
require_relative 'errors'
require_relative 'mldsa'

module Stytch
  module JWTVerifier
    module_function

    # options holds the claim checks only; the header's alg picks the key table and the one allowed algorithm.
    def decode(token, jwks_cache, options)
      header = unverified_header(token)
      return JWT.decode(token, nil, true, options.merge(jwks: jwks_cache.loader, algorithms: ['RS256'])) unless header['alg'] == MLDSA::ALG

      key = jwks_cache.mldsa_key(header['kid'])
      raise JWTKeyNotFoundError, header['kid'] if key.nil?

      JWT.decode(token, key, true, options.merge(algorithms: [MLDSA44.new]))
    end

    def unverified_header(token)
      header = JSON.parse(Base64.urlsafe_decode64(token.to_s.split('.').first.to_s))
      header.is_a?(Hash) ? header : {}
    rescue ArgumentError, EncodingError, JSON::ParserError
      {}
    end
  end
end
