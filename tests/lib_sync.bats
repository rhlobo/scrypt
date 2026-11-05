#!/usr/bin/env bats
load helpers

setup(){ setup_env; }

@test "lib.sh is identical to the dcrypt repo's copy" {
    local other="${REPO}/../dcrypt/lib.sh"
    [ -f "${other}" ] || skip "dcrypt is not checked out next door"
    cmp "${REPO}/lib.sh" "${other}"
}
