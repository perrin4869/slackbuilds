# shellcheck shell=bash
# Sourced by tests/stubs/curl, never executed.
# Scenario for tests/stubs/curl: newreleases.io, where
# $CURL_STUB_NEWRELEASESIO_PROJECTS is a file holding the listing as it stands.
curl_stub() {
    case " $* " in
        *" -X GET "*) cat "${CURL_STUB_NEWRELEASESIO_PROJECTS}" ;;
        *" -X POST "*) printf '{"id":"new"}\n' ;;
        *" -X DELETE "*) printf '{"message":"OK","code":200}\n' ;;
    esac
    return 0
}
