# frozen_string_literal: true

require 'uri'

module Stytch
  module RequestHelper
    def get_request(path, headers)
      validate_path!(path)
      @connection.get(
        path,
        nil,
        headers
      ).body
    end

    def post_request(path, payload, headers)
      validate_path!(path, query: false)
      @connection.post(
        path,
        payload,
        headers
      ).body
    end

    def put_request(path, payload, headers)
      validate_path!(path, query: false)
      @connection.put(
        path,
        payload,
        headers
      ).body
    end

    def delete_request(path, headers)
      validate_path!(path, query: false)
      @connection.delete(
        path,
        nil,
        headers
      ).body
    end

    def request_with_query_params(path, params)
      validate_path!(path, query: false)
      request = path
      params.compact.each_with_index do |p, i|
        request += if i.zero?
                     "?#{URI.encode_www_form_component(p[0])}=#{URI.encode_www_form_component(p[1])}"
                   else
                     "&#{URI.encode_www_form_component(p[0])}=#{URI.encode_www_form_component(p[1])}"
                   end
      end
      request
    end

    def encode_path_param(value)
      value = value.to_s
      raise ArgumentError, "Invalid path parameter: #{value.inspect}" if ['', '.', '..'].include?(value)

      value.b.gsub(/[^A-Za-z0-9\-._~]/n) { |c| format('%%%02X', c.ord) }.force_encoding(Encoding::UTF_8)
    end

    def validate_path!(path, query: true)
      layer = query ? path.split('?', 2).first : path
      5.times do
        raise ArgumentError, "Invalid request path: #{path.inspect}" if unsafe_path_layer?(layer)

        decoded = URI::DEFAULT_PARSER.unescape(layer)
        return if decoded == layer

        layer = decoded
      end
      raise ArgumentError, "Invalid request path: #{path.inspect}"
    end

    def unsafe_path_layer?(layer)
      layer =~ /[?#\\]|%(2e|2f|5c|3f|23)/i || layer.split('/').any? { |segment| ['.', '..'].include?(segment) }
    end
  end
end
