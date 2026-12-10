# Revokes the "Apple Development" certificate this build made, so they don't pile up on the account.
#
# Every cloud build signs on a fresh machine, so automatic signing makes a new development certificate each
# time, and the account allows only a few: after about ten builds the next one stops with "Your account has
# reached the maximum number of certificates". This runs at the end of the TestFlight job and revokes only
# certificates whose private key is in THIS runner's keychain, which are exactly the ones this build made
# (the machine starts empty and is thrown away). Distribution certificates and anyone's own development
# certificate are never in that keychain, so they are never touched.
#
# Needs ASC_KEY_PATH, ASC_KEY_ID and ASC_ISSUER_ID. Never fails the build: any problem is printed and the
# script ends normally. Nothing that identifies the account is printed (the repository's logs are public).

require "base64"
require "json"
require "net/http"
require "openssl"
require "uri"

def b64(data)
  Base64.urlsafe_encode64(data, padding: false)
end

# A short-lived App Store Connect token, signed with the build's key (ES256).
def token
  key = OpenSSL::PKey.read(File.read(ENV.fetch("ASC_KEY_PATH")))
  now = Time.now.to_i
  head = b64({ alg: "ES256", kid: ENV.fetch("ASC_KEY_ID"), typ: "JWT" }.to_json)
  body = b64({ iss: ENV.fetch("ASC_ISSUER_ID"), iat: now, exp: now + 600, aud: "appstoreconnect-v1" }.to_json)
  der = key.sign(OpenSSL::Digest.new("SHA256"), "#{head}.#{body}")
  r, s = OpenSSL::ASN1.decode(der).value.map { |n| n.value.to_s(2).rjust(32, "\x00".b)[-32, 32] }
  "#{head}.#{body}.#{b64(r + s)}"
end

def normal(serial)
  serial.to_s.upcase.sub(/\A0+/, "")
end

# Serial numbers of the development certificates in this machine's keychains.
def serials_here
  pems = `security find-certificate -a -p 2>/dev/null`.scan(/-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----/m)
  pems.filter_map do |pem|
    cert = OpenSSL::X509::Certificate.new(pem)
    name = cert.subject.to_a.find { |part| part[0] == "CN" }&.fetch(1).to_s
    normal(cert.serial.to_s(16)) if name.start_with?("Apple Development", "iPhone Developer")
  rescue OpenSSL::X509::CertificateError
    nil
  end.uniq
end

def call(method, path, jwt)
  uri = URI("https://api.appstoreconnect.apple.com#{path}")
  request = (method == :delete ? Net::HTTP::Delete : Net::HTTP::Get).new(uri)
  request["Authorization"] = "Bearer #{jwt}"
  Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 20, read_timeout: 30) { |http| http.request(request) }
end

begin
  mine = serials_here
  if mine.empty?
    puts "No development certificate was made on this machine. Nothing to revoke."
    exit 0
  end
  jwt = token
  listed = call(:get, "/v1/certificates?limit=200&fields%5Bcertificates%5D=serialNumber,certificateType", jwt)
  unless listed.is_a?(Net::HTTPSuccess)
    puts "Couldn't list the account's certificates (HTTP #{listed.code}). Nothing was revoked."
    exit 0
  end
  all = JSON.parse(listed.body).fetch("data", [])
  development = all.select { |c| c.dig("attributes", "certificateType").to_s.include?("DEVELOPMENT") }
  made_here = development.select { |c| mine.include?(normal(c.dig("attributes", "serialNumber"))) }
  puts "Development certificates on the account: #{development.count}. Made by this build: #{made_here.count}."
  made_here.each do |c|
    answer = call(:delete, "/v1/certificates/#{c.fetch("id")}", jwt)
    puts(answer.is_a?(Net::HTTPSuccess) ? "Revoked this build's certificate." : "Couldn't revoke this build's certificate (HTTP #{answer.code}).")
  end
rescue StandardError => e
  puts "Certificate cleanup skipped: #{e.class}."
end
