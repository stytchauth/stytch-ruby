# frozen_string_literal: true

require 'spec_helper'
require 'faraday'

class TestRequestHelper
  include Stytch::RequestHelper
end

RSpec.describe Stytch::RequestHelper do
  let(:helper) { TestRequestHelper.new }

  describe 'headers on GET and DELETE' do
    let(:seen) { {} }
    let(:headers) { { 'X-Stytch-Member-Session' => 'secret-jwt' } }

    before do
      captured = seen
      stubs = Faraday::Adapter::Test::Stubs.new do |stub|
        handler = lambda do |env|
          captured[:query] = env.url.query
          captured[:headers] = env.request_headers
          [200, {}, '{}']
        end
        stub.get('/v1/test', &handler)
        stub.delete('/v1/test', &handler)
      end
      connection = Faraday.new(url: 'https://test.stytch.com') { |f| f.adapter :test, stubs }
      helper.instance_variable_set(:@connection, connection)
    end

    %i[get_request delete_request].each do |method|
      it "#{method} sends headers as headers, not query params" do
        helper.send(method, '/v1/test', headers)

        expect(seen[:query]).to be_nil
        expect(seen[:headers]['X-Stytch-Member-Session']).to eq('secret-jwt')
      end
    end
  end

  describe '#request_with_query_params' do
    it 'URL encodes query parameters correctly' do
      path = '/v1/b2b/organizations/org123/member'
      params = { email_address: 'user+test@example.com', member_id: 'member123' }

      result = helper.request_with_query_params(path, params)

      expect(result).to eq('/v1/b2b/organizations/org123/member?email_address=user%2Btest%40example.com&member_id=member123')
    end

    it 'handles empty params' do
      path = '/v1/b2b/organizations/org123'
      params = {}

      result = helper.request_with_query_params(path, params)

      expect(result).to eq('/v1/b2b/organizations/org123')
    end

    it 'skips nil values' do
      path = '/v1/b2b/organizations/org123/member'
      params = { email_address: 'test@example.com', member_id: nil }

      result = helper.request_with_query_params(path, params)

      expect(result).to eq('/v1/b2b/organizations/org123/member?email_address=test%40example.com')
    end

    it 'URL encodes special characters in parameter names and values' do
      path = '/test'
      params = { 'param with spaces' => 'value&with=chars' }

      result = helper.request_with_query_params(path, params)

      expect(result).to eq('/test?param+with+spaces=value%26with%3Dchars')
    end
  end
end
