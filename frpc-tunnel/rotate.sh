# Fetch a pending venue token from the portal and persist it.
# The current token authenticates the request. HTTPS uses the system CAs.

rotate_token_if_needed() {
  portal_url="$1"
  venue_id="$2"
  token="$3"
  token_file="$4"

  [ -n "${portal_url}" ] || return 0

  response=$(curl -fsS --max-time 15 \
    -H "Content-Type: application/json" \
    -d "{\"user\":\"${venue_id}\",\"token\":\"${token}\"}" \
    "${portal_url%/}/venue/token") || return 0

  echo "${response}" | grep -q '"rotate":true' || return 0

  new_token=$(echo "${response}" | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')
  [ -n "${new_token}" ] || return 1

  umask 077
  printf '%s\n' "${new_token}" > "${token_file}.new"
  mv "${token_file}.new" "${token_file}"

  curl -fsS --max-time 15 \
    -H "Content-Type: application/json" \
    -d "{\"user\":\"${venue_id}\",\"token\":\"${new_token}\"}" \
    "${portal_url%/}/venue/token/confirm" >/dev/null || true

  echo "${new_token}"
}
