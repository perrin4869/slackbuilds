# shellcheck shell=bash
# Sourced by tests/stubs/curl, never executed.
# Scenario for tests/stubs/curl: newreleases.io, where $PROJECTS_FILE holds the
# listing as it currently stands.
curl_stub() {
    case " $* " in
        *" -X GET "*) cat "${PROJECTS_FILE}" ;;
        *" -X POST "*) printf '{"id":"new"}\n' ;;
        *" -X DELETE "*) printf '{"message":"OK","code":200}\n' ;;
    esac
    return 0
}
