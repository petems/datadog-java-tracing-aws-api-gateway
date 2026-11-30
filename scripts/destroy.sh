#!/usr/bin/env bash
# Tear everything down (also revokes the Agent API key and retention filter).
source "$(dirname "$0")/_common.sh"
need_env DD_API_KEY; need_env DD_APP_KEY
check_aws
tf destroy -input=false "$@"
