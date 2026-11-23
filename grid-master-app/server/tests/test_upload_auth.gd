extends GutTest
## Tests for UploadAuth: which upload token the server requires.


func test_configured_token_is_used_on_any_address():
	assert_eq(UploadAuth.required_token("correct-horse-battery-staple", "*"), "correct-horse-battery-staple")
	assert_eq(UploadAuth.required_token("correct-horse-battery-staple", "127.0.0.1"), "correct-horse-battery-staple")


func test_loopback_server_needs_no_token_by_default():
	for address in ["127.0.0.1", "::1", "localhost"]:
		assert_eq(UploadAuth.required_token("", address), "", address)


func test_network_server_without_a_configured_token_gets_a_random_one():
	for address in ["*", "0.0.0.0", "192.168.1.10"]:
		var first := UploadAuth.required_token("", address)
		var second := UploadAuth.required_token("", address)
		assert_eq(first.length(), 32, "random token for %s" % address)
		assert_ne(first, second, "tokens must differ between runs")


func test_too_short_configured_token_is_replaced_even_on_loopback():
	var token := UploadAuth.required_token("abc", "127.0.0.1")
	assert_ne(token, "abc")
	assert_eq(token.length(), 32)


func test_too_long_configured_token_is_replaced():
	var too_long := "a".repeat(UploadAuth.MAX_TOKEN_LENGTH + 1)
	assert_ne(UploadAuth.required_token(too_long, "*"), too_long)


func test_token_matches():
	assert_true(UploadAuth.token_matches("", ""), "no token required")
	assert_true(UploadAuth.token_matches("", "anything"), "no token required, one sent anyway")
	assert_true(UploadAuth.token_matches("correct-horse-battery-staple", "correct-horse-battery-staple"))
	assert_false(UploadAuth.token_matches("correct-horse-battery-staple", ""))
	assert_false(UploadAuth.token_matches("correct-horse-battery-staple", "correct-horse-battery-staplx"))
	assert_false(UploadAuth.token_matches("correct-horse-battery-staple", "correct-horse-battery-staple "))
	assert_false(UploadAuth.token_matches("correct-horse-battery-staple", "a".repeat(UploadAuth.MAX_TOKEN_LENGTH + 1)))
