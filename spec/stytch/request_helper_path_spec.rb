# frozen_string_literal: true

require 'spec_helper'
require 'faraday'

RSpec.describe Stytch::RequestHelper do
  let(:response) { instance_double(Faraday::Response, body: {}) }
  let(:connection) do
    instance_double(Faraday::Connection, get: response, post: response, put: response, delete: response)
  end
  let(:client) do
    Class.new do
      include Stytch::RequestHelper
      def initialize(conn)
        @connection = conn
      end
    end.new(connection)
  end

  ['../x', '..', 'a/../b', '%2e%2e/x', 'a%2Fb', 'a?b=1', 'a#b', 'a\\b',
   '%252e%252e/x', '%25252e%25252e/x', '%25%32%65%25%32%65/x', 'a%252Fb', '%2525252525252e'].each do |bad|
    it "rejects #{bad.inspect}" do
      expect { client.delete_request("/v1/b2b/organizations/#{bad}", {}) }.to raise_error(ArgumentError)
      expect { client.post_request("/v1/b2b/organizations/#{bad}/members", {}, {}) }.to raise_error(ArgumentError)
    end
  end

  it 'rejects traversal in GET paths with query params' do
    path = client.request_with_query_params('/v1/users/../x', { 'a' => 'b' })
    expect { client.get_request(path, {}) }.to raise_error(ArgumentError)
  end

  it 'allows normal IDs and query strings' do
    path = client.request_with_query_params('/v1/users/user-test-123', { 'a' => '../b' })
    expect { client.get_request(path, {}) }.not_to raise_error
    expect { client.delete_request('/v1/b2b/organizations/organization-test-1/members/member-test-2', {}) }.not_to raise_error
    expect { client.delete_request('/v1/users/a%20b/x.y', {}) }.not_to raise_error
  end
end
