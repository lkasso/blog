# frozen_string_literal: true

# One-time (and recovery) login for the X step of the Crosspost workflow.
# Run it on your own machine, in your own terminal:
#
#   ruby scripts/x_auth.rb
#
# It asks for the app's OAuth 2.0 Client ID and Client Secret (typed input is
# hidden), opens X's approval page in your browser, catches the redirect on
# http://127.0.0.1:8976/callback, trades the code for tokens, and saves
# X_CLIENT_ID, X_CLIENT_SECRET and X_REFRESH_TOKEN as secrets of the
# repository's "crosspost" environment with `gh secret set --env`. No secret is printed. Needs the gh CLI, logged in with
# access to this repository.
#
# The app's callback URL in console.x.com must be exactly
# http://127.0.0.1:8976/callback. Scopes requested: tweet.read tweet.write
# users.read offline.access (offline.access is what yields a refresh token).
#
# Run it again whenever the X step reports that refreshing the token failed.

require "base64"
require "digest"
require "io/console"
require "json"
require "net/http"
require "open3"
require "securerandom"
require "socket"
require "uri"

# Override with X_AUTH_PORT if something else already listens here; the
# callback URL in console.x.com must use the same port.
PORT = Integer(ENV.fetch("X_AUTH_PORT", "8976"))
REDIRECT = "http://127.0.0.1:#{PORT}/callback"
SCOPES = "tweet.read tweet.write users.read offline.access"
ENVIRONMENT = "crosspost"
AUTHORIZE = "https://x.com/i/oauth2/authorize"
TOKEN = "https://api.x.com/2/oauth2/token"

def ask(prompt, secret: false)
  print prompt
  value = secret ? $stdin.noecho(&:gets) : $stdin.gets
  puts if secret
  value.to_s.strip
end

def gh_secret(name, value)
  _, err, status = Open3.capture3("gh", "secret", "set", name, "--env", ENVIRONMENT, stdin_data: value)
  abort "gh secret set #{name} failed: #{err.strip}" unless status.success?
  puts "saved #{name}"
end

abort "The gh CLI is required (https://cli.github.com)" unless system("gh", "--version", out: File::NULL)

# Bound first, so a busy port fails before you type anything.
begin
  server = TCPServer.new("127.0.0.1", PORT)
rescue Errno::EADDRINUSE
  abort "Port #{PORT} is in use. Pick a free one with X_AUTH_PORT=NNNN, and set the app's callback URL to http://127.0.0.1:NNNN/callback to match."
end

client_id = ask("OAuth 2.0 Client ID: ")
client_secret = ask("OAuth 2.0 Client Secret (hidden): ", secret: true)
abort "Both are required" if client_id.empty? || client_secret.empty?

verifier = SecureRandom.urlsafe_base64(64)
challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
state = SecureRandom.hex(16)
url = "#{AUTHORIZE}?#{URI.encode_www_form(
  'response_type' => 'code', 'client_id' => client_id, 'redirect_uri' => REDIRECT,
  'scope' => SCOPES, 'state' => state, 'code_challenge' => challenge, 'code_challenge_method' => 'S256'
).gsub('+', '%20')}"

puts "Opening X in your browser. Sign in as the account that should post, then approve."
puts "If no browser opens, visit:\n#{url}"
system("open", url) || system("xdg-open", url, err: File::NULL)

code = nil
until code
  client = server.accept
  request_line = client.gets.to_s
  query = URI.decode_www_form(URI(request_line.split[1].to_s).query.to_s).to_h
  while (line = client.gets) && line != "\r\n"; end
  message =
    if query["error"]
      "X returned an error: #{query['error']}"
    elsif query["state"] != state
      "State mismatch; ignoring this request."
    elsif query["code"]
      code = query["code"]
      "Done. You can close this tab and go back to the terminal."
    else
      "Waiting for X's redirect..."
    end
  client.print "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nConnection: close\r\n\r\n#{message}\n"
  client.close
  abort message if query["error"]
end
server.close

uri = URI(TOKEN)
req = Net::HTTP::Post.new(uri)
req["authorization"] = "Basic #{Base64.strict_encode64("#{client_id}:#{client_secret}")}"
req["user-agent"] = "blog-crosspost"
req.set_form_data("grant_type" => "authorization_code", "code" => code,
                  "redirect_uri" => REDIRECT, "code_verifier" => verifier)
res = Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |http| http.request(req) }
abort "Token exchange returned HTTP #{res.code}: #{res.body.to_s[0, 300]}" unless res.code.start_with?("2")

token = JSON.parse(res.body)
refresh = token["refresh_token"].to_s
abort "X issued no refresh token; the app must allow offline.access" if refresh.empty?
granted = token["scope"].to_s.split
missing = SCOPES.split - granted
warn "warning: X did not grant #{missing.join(', ')}" unless granted.empty? || missing.empty?

gh_secret("X_CLIENT_ID", client_id)
gh_secret("X_CLIENT_SECRET", client_secret)
gh_secret("X_REFRESH_TOKEN", refresh)
puts "All three X secrets are saved. Add X_SECRET_WRITER too if you haven't."
