# My Org's server rules, sourced by scripts/check-host.sh. Copy it next to check-host.sh on the server (or run
# check-host.sh from the playbook clone, where it is found in org/).
ORG=myorg
ORG_NAME='My Org'
ORG_OS_ID=ubuntu
ORG_OS_VERSION=24.04
ORG_OS_NAME=Ubuntu
ORG_MAC=AppArmor

# Checks only My Org has. Use: out PASS|WARN|FAIL|SKIP <id> "<message>"
org_checks() {
    out SKIP myorg.example "No My Org server checks yet (org/check-host-org.sh)"
}
