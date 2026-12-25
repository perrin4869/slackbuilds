# shellcheck shell=bash
# Sourced by tests/stubs/gh, never executed.
# Scenario for tests/stubs/gh: what GitHub answers. $GH_STUB_INFO is the body of
# a 200 - the package's .info as it stands upstream - and $GH_STUB_STATUS picks it:
# 200, 404, or anything else for a 401. $GH_STUB_OPEN_PRS is what `gh pr list`
# returns and $GH_STUB_PENDING_INFO what a pending submission holds.
gh_stub() {
    case "$*" in
        *--include*)
            case "${GH_STUB_STATUS:-200}" in
                200) printf 'HTTP/2.0 200 OK\r\n\r\n%s\n' "${GH_STUB_INFO:-}" ;;
                404)
                    printf 'HTTP/2.0 404 Not Found\r\n\r\n'
                    return 1
                    ;;
                *)
                    printf 'HTTP/2.0 401 Unauthorized\r\n\r\n'
                    return 1
                    ;;
            esac
            ;;
        *"pr list"*) printf '%s\n' "${GH_STUB_OPEN_PRS:-0}" ;;
        *ref=update*) printf '%s\n' "${GH_STUB_PENDING_INFO:-}" ;;
    esac
    return 0
}
