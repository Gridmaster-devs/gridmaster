class_name UploadAuth
extends RefCounted
## Decides which upload token the server requires and checks the one a
## client sent. Uploading replaces the game for everyone on the server, so
## it must not be open to anyone who can reach the port.

const TOKEN_ENV := "GRIDMASTER_UPLOAD_TOKEN"
const LOOPBACK_ADDRESSES: Array[String] = ["127.0.0.1", "::1", "localhost"]
## Shortest and longest token accepted from configuration. A wrong token
## costs the sender one connection, so the token's length is what makes
## guessing impractical.
const MIN_TOKEN_LENGTH := 16
const MAX_TOKEN_LENGTH := 256


## Returns the token uploads must present, or "" when none is required.
## - A configured token (GRIDMASTER_UPLOAD_TOKEN) is always used.
## - Without one, a server that only listens on this machine needs no token.
## - Without one, a server reachable from the network gets a random token
##   for this run; the caller logs it so the operator can read it.
static func required_token(configured: String, bind_address: String) -> String:
	if configured.length() >= MIN_TOKEN_LENGTH and configured.length() <= MAX_TOKEN_LENGTH:
		return configured
	if configured.is_empty() and LOOPBACK_ADDRESSES.has(bind_address):
		return ""
	return Crypto.new().generate_random_bytes(16).hex_encode()


## True when `given` equals `expected`. Compares hashes byte by byte without
## stopping early, so the time taken doesn't reveal how much matched.
static func token_matches(expected: String, given: String) -> bool:
	if expected.is_empty():
		return true
	if given.length() > MAX_TOKEN_LENGTH:
		return false
	var a := expected.sha256_buffer()
	var b := given.sha256_buffer()
	var difference := 0
	for i in a.size():
		difference |= a[i] ^ b[i]
	return difference == 0
