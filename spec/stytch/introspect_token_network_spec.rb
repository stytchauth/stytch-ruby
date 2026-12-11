# frozen_string_literal: true

require 'spec_helper'
require 'faraday'

RSpec.shared_examples 'a network token introspection' do |idp_class|
  let(:project_id) { 'project-test-00000000-0000-0000-0000-000000000000' }
  let(:stubs) { Faraday::Adapter::Test::Stubs.new }
  let(:connection) do
    Faraday.new(url: 'https://test.stytch.com/') do |builder|
      builder.request :json
      builder.response :json
      builder.adapter :test, stubs
    end
  end
  let(:claims) do
    {
      'active' => true,
      'sub' => 'user-test-123',
      'scope' => 'read write',
      'aud' => project_id,
      'iss' => "stytch.com/#{project_id}",
      'token_type' => 'access_token',
      'https://stytch.com/organization' => { 'organization_id' => 'organization-test-123' }
    }
  end
  let(:idp) do
    idp_class.new(connection, project_id, instance_double('Stytch::JWKSCache'), instance_double('Stytch::PolicyCache'))
  end

  it 'posts the token to the introspect endpoint' do
    sent = nil
    stubs.post('/v1/oauth2/introspect') do |env|
      sent = JSON.parse(env.body)
      [200, { 'Content-Type' => 'application/json' }, JSON.generate(claims)]
    end

    result = idp.introspect_token_network(token: 'token-test', client_id: 'client-test')

    stubs.verify_stubbed_calls
    expect(sent).to include('token' => 'token-test', 'client_id' => 'client-test')
    expect(result['subject']).to eq('user-test-123')
  end
end

RSpec.describe Stytch::IDP do
  it_behaves_like 'a network token introspection', Stytch::IDP

  context 'with a B2B client' do
    it_behaves_like 'a network token introspection', StytchB2B::IDP
  end
end
