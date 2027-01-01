#!/bin/bash

get_secret() {
    local key="$1"
    local default="$2"
    if [ -f "${CONFIG_LOCAL}" ]; then
        local value=$(grep -oP "\"?${key}\"?\s*:\s*['\"]?\K[^'\",$}]+" "${CONFIG_LOCAL}" 2>/dev/null | head -1)
        if [ -n "${value}" ]; then
            echo "${value}"
            return
        fi
    fi
    echo "${default}"
}
