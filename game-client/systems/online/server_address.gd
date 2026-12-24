class_name ServerAddress
extends RefCounted

# where the game's server is, the key it may want from everyone, and who we
# are there: our name and the secret that proves it is ours.

## https://host[:port], with no slash at the end. empty: there is no server
var base: String = ""
var key: String = ""
var name: String = ""
var secret: String = ""


static func from_settings(settings: GameSettings) -> ServerAddress:
	var a: ServerAddress = ServerAddress.new()
	a.base = parse(settings.online_server())
	a.key = settings.online_key()
	var account: OnlineAccount = OnlineAccount.at(a.base)
	a.name = account.name
	a.secret = account.secret
	return a


## what somebody typed, as a base url, or "" when it cannot be one. without a
## scheme it is https, since every request carries the secret, except on this
## machine or this network, where servers hardly ever have a certificate.
static func parse(typed: String) -> String:
	var rest: String = typed.strip_edges()
	var scheme: String = ""
	if rest.contains("://"):
		scheme = rest.get_slice("://", 0).to_lower()
		rest = rest.substr(scheme.length() + 3)
		if scheme != "http" and scheme != "https":
			return ""
	while rest.ends_with("/"):
		rest = rest.left(-1)
	if host_of(rest).is_empty() or rest.contains(" "):
		return ""
	if scheme.is_empty():
		scheme = "http" if is_nearby(rest) else "https"
	return "%s://%s" % [scheme, rest]


## true for an address on this machine or a home network.
static func is_nearby(address: String) -> bool:
	var host: String = host_of(address)
	if host == "localhost" or host == "::1" or host.ends_with(".local"):
		return true
	if not host.is_valid_ip_address():
		return not host.is_empty() and not host.contains(".")
	if host.contains(":"):
		return host.begins_with("fe80:") or host.begins_with("fd")
	var parts: PackedStringArray = host.split(".")
	match parts[0]:
		"127", "10":
			return true
		"192":
			return parts[1] == "168"
		"172":
			return parts[1].to_int() >= 16 and parts[1].to_int() <= 31
		"169":
			return parts[1] == "254"
	return false


static func host_of(address: String) -> String:
	var s: String = address.trim_prefix("http://").trim_prefix("https://").get_slice("/", 0).to_lower()
	if s.begins_with("["):
		return s.substr(1).get_slice("]", 0)
	# an ipv6 address without brackets has no port to cut off
	return s if s.count(":") > 1 else s.get_slice(":", 0)


func exists() -> bool:
	return not base.is_empty()


## true when anybody on the way can read what is sent, the secret included.
func is_readable_on_the_way() -> bool:
	return base.begins_with("http://") and not is_nearby(base)


func websocket(path: String) -> String:
	return "ws" + base.trim_prefix("http") + path


func headers() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if not key.is_empty():
		out.append("X-API-Key: " + key)
	if not secret.is_empty():
		out.append("Authorization: Bearer " + secret)
	return out
