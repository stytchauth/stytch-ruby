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
    expect { client.request_with_query_params('/v1/users/../x', { 'a' => 'b' }) }.to raise_error(ArgumentError)
    expect { client.get_request('/v1/users/../x?a=b', {}) }.to raise_error(ArgumentError)
  end

  it 'rejects GET paths with delimiters when there are no query params' do
    expect { client.get_request(client.request_with_query_params('/v1/users/a?b', {}), {}) }.to raise_error(ArgumentError)
    expect { client.get_request(client.request_with_query_params('/v1/users/a#b', {}), {}) }.to raise_error(ArgumentError)
  end

  describe '#encode_path_param' do
    it 'percent-encodes reserved and special characters' do
      expect(client.encode_path_param(%(a b"c'd<e>f&g+h@i))).to eq('a%20b%22c%27d%3Ce%3Ef%26g%2Bh%40i')
      expect(client.encode_path_param('a/b?c#d\\e%f')).to eq('a%2Fb%3Fc%23d%5Ce%25f')
      expect(client.encode_path_param('ü-test')).to eq('%C3%BC-test')
    end

    it 'leaves unreserved characters alone' do
      expect(client.encode_path_param('user-test_1.a~b')).to eq('user-test_1.a~b')
    end

    ['', '.', '..', nil].each do |bad|
      it "rejects #{bad.inspect}" do
        expect { client.encode_path_param(bad) }.to raise_error(ArgumentError)
      end
    end
  end

  describe 'generated endpoints' do
    let(:users) { Stytch::Users.new(connection) }
    let(:organizations) { StytchB2B::Organizations.new(connection) }

    it 'sends encoded path parameters' do
      users.delete(user_id: 'user test+1')
      expect(connection).to have_received(:delete).with('/v1/users/user%20test%2B1', nil, {})
      users.get(user_id: 'user-test-1')
      expect(connection).to have_received(:get).with('/v1/users/user-test-1', nil, {})
    end

    it 'rejects path parameters that span segments without sending' do
      ['organization-test-1/members/member-test-2', 'organization-test-1?', '..', ''].each do |id|
        expect { organizations.delete(organization_id: id) }.to raise_error(ArgumentError)
        expect { organizations.get(organization_id: id) }.to raise_error(ArgumentError)
      end
      expect(connection).not_to have_received(:delete)
      expect(connection).not_to have_received(:get)
    end
  end

  it 'allows normal IDs and query strings' do
    path = client.request_with_query_params('/v1/users/user-test-123', { 'a' => '../b' })
    expect { client.get_request(path, {}) }.not_to raise_error
    expect { client.delete_request('/v1/b2b/organizations/organization-test-1/members/member-test-2', {}) }.not_to raise_error
    expect { client.delete_request('/v1/users/a%20b/x.y', {}) }.not_to raise_error
  end
end
