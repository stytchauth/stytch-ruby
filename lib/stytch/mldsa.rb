# frozen_string_literal: true

require 'base64'
require 'jwt'
require 'openssl'
require_relative 'errors'

module Stytch
  module MLDSA
    ALG = 'ML-DSA-44'
    PUBLIC_KEY_BYTES = 1312
    # SubjectPublicKeyInfo header for an ML-DSA-44 key (OID 2.16.840.1.101.3.4.3.17) with a 1312-byte BIT STRING.
    SPKI_PREFIX = ['30820532300b06096086480165030403110382052100'].pack('H*').freeze

    module_function

    # Raises MLDSAUnsupportedError when OpenSSL cannot load ML-DSA keys.
    def public_key(pub)
      raw = Base64.urlsafe_decode64(pub.to_s)
      raise ArgumentError, "ML-DSA-44 public key must be #{PUBLIC_KEY_BYTES} bytes, got #{raw.bytesize}" unless raw.bytesize == PUBLIC_KEY_BYTES

      begin
        OpenSSL::PKey.read(SPKI_PREFIX + raw)
      rescue OpenSSL::PKey::PKeyError
        raise MLDSAUnsupportedError
      end
    end

    # PKey#oid raises for ML-DSA keys, so the key type is read from the SPKI DER instead.
    def public_key?(key)
      return false unless key.is_a?(OpenSSL::PKey::PKey) && key.respond_to?(:public_to_der)

      der = key.public_to_der
      der.bytesize == SPKI_PREFIX.bytesize + PUBLIC_KEY_BYTES && der.start_with?(SPKI_PREFIX)
    rescue OpenSSL::PKey::PKeyError
      false
    end
  end

  # A ruby-jwt algorithm that verifies ML-DSA-44 signatures (pure mode, empty context).
  class MLDSA44
    include JWT::JWA::SigningAlgorithm

    def initialize
      @alg = MLDSA::ALG
    end

    def verify(data:, signature:, verification_key:)
      raise JWT::VerificationError, 'ML-DSA-44 verification needs an ML-DSA-44 public key' unless MLDSA.public_key?(verification_key)

      verification_key.verify(nil, signature, data)
    rescue OpenSSL::PKey::PKeyError
      false
    end
  end
end
