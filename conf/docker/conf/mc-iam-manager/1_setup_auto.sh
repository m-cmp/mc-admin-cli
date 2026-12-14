#!/bin/bash

# Prevent UID variable conflict — use .env.setup file
source .env

# ---- 출력 규칙 ----
# 요청 본문, 응답 본문 전체, 비밀번호와 토큰(일부라도)은 출력하지 않는다. 이 스크립트의 출력은 컨테이너 로그에 남는다.

# 표준 입력에서 비밀값으로 보이는 문자열을 가린다.
# 이름이 password·_pass·secret·token 으로 끝나는 변수(대소문자 무관)의 값, "password=..." 같은 쌍, 32자 이상 이어지는 문자열(토큰 등)이 대상이다.
mask_secrets() {
    local text name
    text=$(cat)
    for name in $(compgen -v | grep -iE '(password|_pass|secret|token)$'); do
        [ -n "${!name}" ] && text="${text//"${!name}"/<hidden>}"
    done
    printf '%s\n' "$text" | sed -E \
        -e 's/(([Pp]assword|PASSWORD|[Ss]ecret|SECRET|[Tt]oken|TOKEN|[Aa]uthorization|[Bb]earer)["'"'"']?[[:space:]]*[:=]?[[:space:]]*["'"'"']?)[^[:space:],"'"'"'}]{6,}/\1<hidden>/g' \
        -e 's/[A-Za-z0-9_+=.-]{32,}/<hidden>/g'
}

# print_response <제목> <응답 본문>: JSON 의 message·error·errorCode 만 가려서 보여 준다. 항상 0 을 돌려준다.
print_response() {
    local msg
    msg=$(printf '%s' "$2" | jq -r 'if type == "object" then [.message, .error, .errorCode] | map(select(type == "string" and . != "")) | unique | join(" / ") else "" end' 2>/dev/null | tr '\r\n' '  ' | mask_secrets | cut -c1-300)
    if [ -n "${msg// /}" ]; then
        echo "$1: $msg"
    else
        echo "$1: (response body not shown, ${#2} characters)"
    fi
    return 0
}

# print_auth_response <제목> <응답 본문>: 비밀번호를 보내는 요청(로그인·초기 설정·서비스 등록)용. 서버가 쓰는 고정 문구일 때만 보여 준다. 항상 0 을 돌려준다.
print_auth_response() {
    local msg
    msg=$(printf '%s' "$2" | jq -r 'if type == "object" then ([.message, .error] | map(select(type == "string" and . != "")) | first // "") else "" end' 2>/dev/null)
    case "$msg" in
        "platform admin is already initialized"|"Failed to check existing platform admin"|\
        "Keycloak configuration is not initialized"|"Failed to login as admin"|"Failed to get admin token"|\
        "Failed to setup initial admin"|"Invalid request body"|"Initial admin setup completed successfully"|\
        "Invalid request format"|"Please enter user ID and password"|\
        "Keycloak user information not found (possible account synchronization issue)")
            echo "$1: $msg" ;;
        "Authentication failed:"*)
            echo "$1: Authentication failed" ;;
        *)
            echo "$1: (response body not shown, ${#2} characters)" ;;
    esac
    return 0
}
# ---- 출력 규칙 끝 ----

# Automated setup function
auto_setup() {
    echo "=== Starting automated setup process ==="
    
    # 1. Platform admin initialization
    echo "Step 1: Initializing platform admin..."
    init_platform_admin
    if [ $? -ne 0 ]; then
        echo "ERROR: Platform admin initialization failed"
        return 1
    fi
    echo "✓ Platform admin initialized successfully"
    
    # 2. Login
    echo "Step 2: Logging in..."
    login
    if [ $? -ne 0 ]; then
        echo "ERROR: Login failed"
        return 1
    fi
    echo "✓ Login successful"
    
    # 3. Role data initialization
    echo "Step 3: Initializing predefined roles..."
    init_predefined_roles
    if [ $? -ne 0 ]; then
        echo "ERROR: Role initialization failed"
        return 1
    fi
    echo "✓ Predefined roles initialized successfully"
    
    # 4. Menu data initialization
    echo "Step 4: Initializing menu data..."
    init_menu
    if [ $? -ne 0 ]; then
        echo "ERROR: Menu initialization failed"
        return 1
    fi
    echo "✓ Menu data initialized successfully"

    # 5. API resource data initialization
    echo "Step 5: Initializing API resources..."
    init_api_resources
    if [ $? -ne 0 ]; then
        echo "ERROR: API resources initialization failed"
        return 1
    fi
    echo "✓ API resources initialized successfully"

    # 5-1. Register framework service URLs (must precede sync-projects in the service registry)
    echo "Step 5-1: Registering framework service URLs..."
    register_framework_services
    if [ $? -ne 0 ]; then
        echo "ERROR: Framework service registration failed"
        return 1
    fi
    echo "✓ Framework services registered successfully"

    # 5-2. Update iframe service URLs to public-accessible addresses
    echo "Step 5-2: Updating iframe service URLs to public addresses..."
    update_public_service_urls
    if [ $? -ne 0 ]; then
        echo "WARNING: Public service URL update failed (non-fatal, iframe may not render remotely)"
    else
        echo "✓ Public service URLs updated successfully"
    fi

    # 6. Project sync
    echo "Step 6: Syncing projects..."
    sync_projects
    if [ $? -ne 0 ]; then
        echo "ERROR: Project sync failed"
        return 1
    fi
    echo "✓ Projects synced successfully"
    
    # 6-1. Ensure the OIDC client for CSP temporary credentials (create if missing + audience mapper)
    echo "Step 6-1: Ensuring Keycloak OIDC client..."
    ensure_oidc_client
    if [ $? -ne 0 ]; then
        echo "WARNING: Keycloak OIDC client ensure failed (non-fatal) — CSP temporary credentials will fail with invalid_client"
    else
        echo "✓ Keycloak OIDC client ensured"
    fi

    # 7. Keycloak client redirect URI configuration
    echo "Step 7: Configuring Keycloak client redirect URIs..."
    configure_keycloak_client_uris
    if [ $? -ne 0 ]; then
        echo "WARNING: Keycloak client redirect URI configuration failed (non-fatal)"
    else
        echo "✓ Keycloak client redirect URIs configured successfully"
    fi

    # 8. Workspace-project mapping
    echo "Step 8: Mapping workspace to all projects..."
    map_workspace_projects
    if [ $? -ne 0 ]; then
        echo "ERROR: Workspace-project mapping failed"
        return 1
    fi
    echo "✓ Workspace-project mapping completed successfully"

    # 9. AWS CSP configuration (skipped if MC_IAM_MANAGER_AWS_ACCOUNT_ID=notyet)
    echo "Step 9: Initializing AWS CSP configuration..."
    init_aws_csp_config
    if [ $? -ne 0 ]; then
        echo "WARNING: AWS CSP configuration failed (non-fatal)"
    else
        echo "✓ AWS CSP configuration completed"
    fi

    echo "=== Automated setup completed successfully ==="
}

init_platform_admin() {
    echo "=== Starting Platform Admin Initialization ==="
    echo "Target URL: $MC_IAM_MANAGER_HOST/api/initial-admin"
    echo "Admin Email: $MC_IAM_MANAGER_PLATFORMADMIN_EMAIL"
    echo "Admin Username: $MC_IAM_MANAGER_PLATFORMADMIN_ID"
    
    # Use environment variables
    json_data=$(jq -n \
        --arg email "$MC_IAM_MANAGER_PLATFORMADMIN_EMAIL" \
        --arg password "$MC_IAM_MANAGER_PLATFORMADMIN_PASSWORD" \
        --arg username "$MC_IAM_MANAGER_PLATFORMADMIN_ID" \
        '{email: $email, password: $password, username: $username}')
    
    
    response=$(curl -s -w "HTTPSTATUS:%{http_code}" -X POST \
        --header 'Content-Type: application/json' \
        --data "$json_data" \
        "$MC_IAM_MANAGER_HOST/api/initial-admin")
    
    # Split HTTP status code and response body
    http_code=$(echo $response | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    response_body=$(echo $response | sed -e 's/HTTPSTATUS\:.*//g')
    
    echo "Platform admin init HTTP Status: $http_code"
    print_auth_response "Platform admin init Response Body" "$response_body"
    
    # Validate response
    if [ $? -ne 0 ]; then
        echo "ERROR: Failed to make request to platform admin API"
        echo "curl exit code: $?"
        return 1
    fi
    
    # mc-iam-manager 0.7.3+ 는 설치가 끝난 뒤(platformAdmin 사용자가 있으면) initial-admin 을 403 으로 막는다 (IAM-BUG-014).
    # 재실행(업그레이드 후 부트스트랩 등)에서는 이미 초기화된 것이므로 건너뛰고 다음 단계로 진행한다.
    if [ "$http_code" = "403" ] && echo "$response_body" | grep -q "already initialized"; then
        echo "ⓘ Platform admin is already initialized — skipping initial-admin"
        return 0
    fi

    # Check HTTP status code
    if [ "$http_code" != "200" ] && [ "$http_code" != "201" ]; then
        echo "ERROR: Platform admin initialization failed with HTTP status $http_code"
        return 1
    fi
    
    # Validate JSON response
    if ! echo "$response_body" | jq . > /dev/null 2>&1; then
        echo "ERROR: Invalid JSON response from platform admin API"
        print_auth_response "Raw response" "$response_body"
        return 1
    fi
    
    # Check success (verify no error field in response)
    if echo "$response_body" | jq -e '.error' > /dev/null 2>&1; then
        echo "ERROR: Platform admin initialization failed with error in response"
        echo "Error details:"
        print_auth_response "Error" "$response_body"
        return 1
    fi
    
    echo "✓ Platform admin initialized successfully"
    return 0
}

login() {
    echo "=== Starting Login Process ==="
    echo "Target URL: $MC_IAM_MANAGER_HOST/api/auth/login"
    
    # Use platform admin credentials from environment variables
    if [ -z "$MC_IAM_MANAGER_PLATFORMADMIN_ID" ] || [ -z "$MC_IAM_MANAGER_PLATFORMADMIN_PASSWORD" ]; then
        echo "ERROR: Platform admin credentials not found in .env file"
        echo "Please check MC_IAM_MANAGER_PLATFORMADMIN_ID and MC_IAM_MANAGER_PLATFORMADMIN_PASSWORD in .env"
        return 1
    fi
    
    echo "Using platform admin ID: $MC_IAM_MANAGER_PLATFORMADMIN_ID"
    
    # Build login request JSON
    login_json=$(jq -n \
        --arg id "$MC_IAM_MANAGER_PLATFORMADMIN_ID" \
        --arg password "$MC_IAM_MANAGER_PLATFORMADMIN_PASSWORD" \
        '{id: $id, password: $password}')
    
    
    response=$(curl -s -w "HTTPSTATUS:%{http_code}" --location --header 'Content-Type: application/json' \
        --data "$login_json" \
        "$MC_IAM_MANAGER_HOST/api/auth/login")
    
    # Split HTTP status code and response body
    http_code=$(echo $response | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    response_body=$(echo $response | sed -e 's/HTTPSTATUS\:.*//g')
    
    echo "Login HTTP Status: $http_code"
    print_auth_response "Login Response Body" "$response_body"
    
    # Validate response
    if [ $? -ne 0 ]; then
        echo "ERROR: Failed to make login request"
        echo "curl exit code: $?"
        return 1
    fi
    
    # Check HTTP status code
    if [ "$http_code" != "200" ]; then
        echo "ERROR: Login failed with HTTP status $http_code"
        return 1
    fi
    
    # Debug: check if jq is installed
    if ! command -v jq &> /dev/null; then
        echo "ERROR: jq is not installed. Please install jq first."
        return 1
    fi
    
    # Debug: verify response is valid JSON
    if ! echo "$response_body" | jq . > /dev/null 2>&1; then
        echo "ERROR: Invalid JSON response"
        print_auth_response "Raw response" "$response_body"
        return 1
    fi
    
    # Debug: check if access_token field exists in response
    if ! echo "$response_body" | jq -e '.access_token' > /dev/null 2>&1; then
        echo "ERROR: access_token field not found in response"
        return 1
    fi
    
    MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN="$(echo "$response_body" | jq -r '.access_token')"
    
    # Debug: verify token was extracted successfully
    if [ -z "$MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" ] || [ "$MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" = "null" ]; then
        echo "ERROR: Failed to extract access token"
        return 1
    fi
    
    echo "✓ Access token extracted successfully"
    echo "✓ Login successful"
    return 0
}

init_predefined_roles() {
    echo "Initializing platform roles..."
    IFS=',' read -ra ROLES <<< "$MC_IAM_MANAGER_PREDEFINED_ROLE"
    for role in "${ROLES[@]}"; do
        echo "Creating role: $role"
        json_data=$(jq -n --arg name "$role" --arg description "$role Role" \
            '{name: $name, description: $description, roleTypes: ["workspace", "platform"]}')
        response=$(curl -s -X POST \
            --header 'Content-Type: application/json' \
            --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
            --data "$json_data" \
            "$MC_IAM_MANAGER_HOST/api/roles")
        
        # Validate response
        if [ $? -ne 0 ]; then
            echo "ERROR: Failed to create role: $role"
            return 1
        fi
        
        print_response "Response for role $role" "$response"
        
        # Check success
        if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
            echo "ERROR: Failed to create role: $role"
            return 1
        fi
    done
    echo "Platform roles initialized"
    return 0
}

# IAM now chains role-menu permission seeding onto POST /api/setup/initial-menus
# server-side, so auto_setup no longer calls init_menu_permissions separately.
# The seed file is resolved by IAM itself from its own MC_WEB_CONSOLE_MENUYAML
# (default: the bundled copy mounted at /app/asset/menu/webconsole_menu_resources.yaml;
# a URL is downloaded server-side). Nothing is fetched here.
# IAM seeds menus once: if menus already exist it answers 200 with skipped=true,
# so re-running post-init is idempotent and never overwrites DB-edited menus.
init_menu() {
    echo "Initializing menu data..."
    case "$MC_WEB_CONSOLE_MENUYAML" in
        http://*|https://*)
            # Remote seed: fail fast here with a clear message instead of a vague IAM fallback
            if ! wget -q --spider "$MC_WEB_CONSOLE_MENUYAML"; then
                echo "ERROR: MC_WEB_CONSOLE_MENUYAML is not reachable: $MC_WEB_CONSOLE_MENUYAML"
                return 1
            fi
            ;;
        *)
            echo "Menu seed source: local file in IAM container ($MC_WEB_CONSOLE_MENUYAML)"
            ;;
    esac

    response=$(curl -s -X POST \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        "$MC_IAM_MANAGER_HOST/api/setup/initial-menus")

    # Validate response
    if [ $? -ne 0 ]; then
        echo "ERROR: Failed to initialize menu data"
        return 1
    fi

    print_response "Menu initialization response" "$response"

    # Check success
    if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
        echo "ERROR: Menu initialization failed"
        return 1
    fi

    if [ "$(echo "$response" | jq -r '.skipped // false' 2>/dev/null)" = "true" ]; then
        echo "Menus already seeded ($(echo "$response" | jq -r '.existingMenuCount // "?"') found) — skipped. Use 1_setup_manual.sh option 4b to force a re-seed."
        return 0
    fi

    echo "Menu data initialized"
    return 0
}

# Manual re-seed only — auto_setup no longer calls this (init_menu chains it
# server-side). Use this to re-seed role-menu permissions without re-running
# the whole menu setup.
# Always call without filePath: IAM resolvePermissionSeedPath uses
# MC_WEB_CONSOLE_MENU_PERMISSIONS (if set and .yaml/.yml) or mounted
# /app/asset/menu/permission.yaml. Do not pass post-init ./permission.yaml
# as filePath — that path is not visible inside the IAM container.
init_menu_permissions() {
    echo "Initializing role-menu permissions from YAML..."

    url="$MC_IAM_MANAGER_HOST/api/setup/initial-role-menu-permission-yaml"
    echo "Calling YAML permission seed without filePath (server resolvePermissionSeedPath)"
    http_and_body=$(curl -s -w "\n%{http_code}" -X GET \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        "$url")

    if [ $? -ne 0 ]; then
        echo "ERROR: Failed to call initial-role-menu-permission-yaml"
        return 1
    fi

    http_code=$(printf '%s\n' "$http_and_body" | tail -n1)
    response=$(printf '%s\n' "$http_and_body" | sed '$d')

    print_response "Menu permission (YAML) initialization response (HTTP $http_code)" "$response"

    if [ "$http_code" != "200" ]; then
        echo "ERROR: Menu permission (YAML) initialization failed (HTTP $http_code)"
        echo "Ensure IAM image includes YAML seed API and permission.yaml is mounted."
        return 1
    fi

    if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
        echo "ERROR: Menu permission (YAML) initialization failed"
        return 1
    fi

    echo "Role-menu permissions initialized from YAML"
    return 0
}

init_api_resources() {
    echo "Initializing API resources..."
    if [ -n "$MC_ADMIN_CLI_APIYAML" ]; then
        wget -q -O ./api.yaml "$MC_ADMIN_CLI_APIYAML" && echo "  Downloaded api.yaml from $MC_ADMIN_CLI_APIYAML" || {
            echo "  WARNING: Failed to download api.yaml from $MC_ADMIN_CLI_APIYAML — using local copy"
        }
    else
        echo "  MC_ADMIN_CLI_APIYAML not set — using local api.yaml"
    fi
    if [ ! -f ./api.yaml ]; then
        echo "ERROR: api.yaml not found"
        return 1
    fi
    
    response=$(curl -s -X POST \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        "$MC_IAM_MANAGER_HOST/api/setup/sync-mcmp-apis")
    
    # Validate response
    if [ $? -ne 0 ]; then
        echo "ERROR: Failed to initialize API resources"
        return 1
    fi
    
    print_response "API resources initialization response" "$response"
    
    # Check success
    if echo "$response" | jq -e '.error' > /dev/null 2>&1; then
        echo "ERROR: API resources initialization failed"
        return 1
    fi
    
    echo "API resources initialized"
    return 0
}

register_framework_services() {
    echo "Registering framework service URLs to mcmp_api_services..."

    # Register services defined in the services section of api.yaml via POST /api/mcmp-apis
    # sync-mcmp-apis only registers serviceActions (permissions) and does not handle the service URL registry — register separately

    register_service() {
        local name="$1"
        local version="$2"
        local base_url="$3"
        local auth_type="${4:-none}"
        local auth_user="${5:-}"
        local auth_pass="${6:-}"

        json_data=$(jq -n \
            --arg name "$name" \
            --arg version "$version" \
            --arg baseUrl "$base_url" \
            --arg authType "$auth_type" \
            --arg authUser "$auth_user" \
            --arg authPass "$auth_pass" \
            --argjson isActive true \
            '{name: $name, version: $version, baseUrl: $baseUrl, authType: $authType, authUser: $authUser, authPass: $authPass, isActive: $isActive}')

        response=$(curl -s -w "HTTPSTATUS:%{http_code}" -X POST \
            --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
            --header 'Content-Type: application/json' \
            --data "$json_data" \
            "$MC_IAM_MANAGER_HOST/api/mcmp-apis")

        http_code=$(echo $response | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
        response_body=$(echo $response | sed -e 's/HTTPSTATUS\:.*//g')

        if [ "$http_code" = "201" ]; then
            echo "  ✓ Registered: $name ($base_url)"
        elif [ "$http_code" = "409" ]; then
            # If a record already exists, update base_url, version, and auth credentials
            PGPASSWORD="$MC_IAM_MANAGER_DATABASE_PASSWORD" psql \
                -h "$MC_IAM_MANAGER_DATABASE_HOST" \
                -p "${MC_IAM_MANAGER_DATABASE_PORT:-5432}" \
                -U "$MC_IAM_MANAGER_DATABASE_USER" \
                -d "$MC_IAM_MANAGER_DATABASE_NAME" \
                -c "UPDATE mcmp_api_services SET base_url='$base_url', version='$version', auth_type='$auth_type', auth_user='$auth_user', auth_pass='$auth_pass', updated_at=NOW() WHERE name='$name';" \
                -q 2>/dev/null \
            && echo "  ✓ Updated: $name ($base_url)" \
            || echo "  ✓ Already registered: $name (psql unavailable, skipped)"
        else
            print_auth_response "  ✗ Failed to register $name (HTTP $http_code)" "$response_body"
            return 1
        fi
        return 0
    }

    # Register all frameworks defined in the services section of api.yaml
    # mc-iam-manager itself is excluded from the service URL registry
    local failed=0
    local current_svc=""
    local current_version=""
    local current_baseurl=""
    local current_auth_type=""

    while IFS= read -r line; do
        # Detect service name (2-space indent + line ending with colon)
        if echo "$line" | grep -qE "^  [a-z].*:$"; then
            # Process the previous service
            if [ -n "$current_svc" ] && [ "$current_svc" != "mc-iam-manager" ]; then
                auth_user=""
                auth_pass=""
                if [ "$current_svc" = "mc-infra-manager" ]; then
                    auth_user="${MC_INFRA_MANAGER_API_USERNAME}"
                    auth_pass="${MC_INFRA_MANAGER_API_PASSWORD}"
                elif [ "$current_svc" = "mc-infra-connector" ]; then
                    auth_user="${MC_INFRA_CONNECTOR_API_USERNAME}"
                    auth_pass="${MC_INFRA_CONNECTOR_API_PASSWORD}"
                fi
                register_service "$current_svc" "$current_version" "$current_baseurl" \
                    "${current_auth_type:-none}" "$auth_user" "$auth_pass" || failed=1
            fi
            current_svc=$(echo "$line" | sed 's/^  //; s/:$//')
            current_version=""
            current_baseurl=""
            current_auth_type=""
        elif echo "$line" | grep -q "^    version:"; then
            current_version=$(echo "$line" | awk '{print $2}' | tr -d '"')
        elif echo "$line" | grep -q "^    baseurl:"; then
            current_baseurl=$(echo "$line" | awk '{print $2}')
        elif echo "$line" | grep -q "^      type:"; then
            current_auth_type=$(echo "$line" | awk '{print $2}' | tr -d '"')
        fi
    done < <(sed -n '/^services:/,/^serviceActions:/p' ./api.yaml | head -n -1)

    # Process the last service
    if [ -n "$current_svc" ] && [ "$current_svc" != "mc-iam-manager" ]; then
        auth_user=""
        auth_pass=""
        if [ "$current_svc" = "mc-infra-manager" ]; then
            auth_user="${MC_INFRA_MANAGER_API_USERNAME}"
            auth_pass="${MC_INFRA_MANAGER_API_PASSWORD}"
        elif [ "$current_svc" = "mc-infra-connector" ]; then
            auth_user="${MC_INFRA_CONNECTOR_API_USERNAME}"
            auth_pass="${MC_INFRA_CONNECTOR_API_PASSWORD}"
        fi
        register_service "$current_svc" "$current_version" "$current_baseurl" \
            "${current_auth_type:-none}" "$auth_user" "$auth_pass" || failed=1
    fi

    if [ $failed -ne 0 ]; then
        return 1
    fi

    echo "Framework service registration completed"
    return 0
}

update_public_service_urls() {
    echo "Updating framework service URLs to public-accessible addresses..."

    _public_fe_scheme() {
        case "${MC_IAM_MANAGER_PUBLIC_DOMAIN:-}" in
            localhost|127.0.0.1|mciam.local) echo "http" ;;
            *) echo "https" ;;
        esac
    }

    local public_scheme
    public_scheme=$(_public_fe_scheme)

    # mc-cost-optimizer-fe: replace the internal container URL (http://mc-cost-optimizer-fe:7780)
    # with the nginx proxy URL accessible directly from the browser.
    # /api/getapihosts returns this value as the iframe src in MCIAM_USE=true environments.
    local cost_fe_public_url="${MC_COST_OPTIMIZER_FE_PUBLIC_HOST:-${public_scheme}://${MC_IAM_MANAGER_PUBLIC_DOMAIN}:${MC_COST_OPTIMIZER_FE_PROXY_PORT}}"

    # mc-cost-optimizer-fe is not in the upstream api.yaml, so attempt registration first (idempotent)
    local reg_body
    reg_body=$(printf '{"name":"mc-cost-optimizer-fe","version":"v1","baseUrl":"http://mc-cost-optimizer-fe:7780","authType":"none","authUser":"","authPass":"","isActive":true}')
    local reg_resp
    reg_resp=$(curl -s -w "HTTPSTATUS:%{http_code}" -X POST \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        --data "$reg_body" \
        "$MC_IAM_MANAGER_HOST/api/mcmp-apis")
    local reg_code
    reg_code=$(echo $reg_resp | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    if [ "$reg_code" = "201" ]; then
        echo "  ✓ mc-cost-optimizer-fe registered"
    elif [ "$reg_code" = "409" ]; then
        echo "  ✓ mc-cost-optimizer-fe already registered"
    else
        echo "  ✗ Failed to register mc-cost-optimizer-fe (HTTP $reg_code)"
        return 1
    fi

    # Update baseurl to the external public URL
    local response
    response=$(curl -s -w "HTTPSTATUS:%{http_code}" -X PUT \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        --data "{\"base_url\": \"${cost_fe_public_url}\"}" \
        "$MC_IAM_MANAGER_HOST/api/mcmp-apis/name/mc-cost-optimizer-fe")

    local http_code
    http_code=$(echo $response | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    local response_body
    response_body=$(echo $response | sed -e 's/HTTPSTATUS\:.*//g')

    if [ "$http_code" = "200" ]; then
        echo "  ✓ Updated mc-cost-optimizer-fe baseurl: ${cost_fe_public_url}"
    else
        print_response "  ✗ Failed to update mc-cost-optimizer-fe (HTTP $http_code)" "$response_body"
        return 1
    fi

    # mc-workflow-manager-fe: register and update dedicated iframe nginx HTTPS proxy URL
    # (the original mc-workflow-manager retains its internal URL for internal API calls)
    local wf_public_url="${MC_WORKFLOW_MANAGER_PUBLIC_HOST}"
    reg_body=$(printf '{"name":"mc-workflow-manager-fe","version":"v0.0.1","baseUrl":"http://mc-workflow-manager:18083","authType":"none","authUser":"","authPass":"","isActive":true}')
    reg_resp=$(curl -s -w "HTTPSTATUS:%{http_code}" -X POST \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        --data "$reg_body" \
        "$MC_IAM_MANAGER_HOST/api/mcmp-apis")
    reg_code=$(echo $reg_resp | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    if [ "$reg_code" = "201" ]; then
        echo "  ✓ mc-workflow-manager-fe registered"
    elif [ "$reg_code" = "409" ]; then
        echo "  ✓ mc-workflow-manager-fe already registered"
    else
        echo "  ✗ Failed to register mc-workflow-manager-fe (HTTP $reg_code)"
        return 1
    fi
    response=$(curl -s -w "HTTPSTATUS:%{http_code}" -X PUT \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        --data "{\"base_url\": \"${wf_public_url}\"}" \
        "$MC_IAM_MANAGER_HOST/api/mcmp-apis/name/mc-workflow-manager-fe")
    http_code=$(echo $response | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    response_body=$(echo $response | sed -e 's/HTTPSTATUS\:.*//g')
    if [ "$http_code" = "200" ]; then
        echo "  ✓ Updated mc-workflow-manager-fe baseurl: ${wf_public_url}"
    else
        print_response "  ✗ Failed to update mc-workflow-manager-fe (HTTP $http_code)" "$response_body"
        return 1
    fi

    # mc-data-manager-fe: register and update dedicated iframe nginx HTTPS proxy URL
    local dm_public_url="${MC_DATA_MANAGER_PUBLIC_HOST}"
    reg_body=$(printf '{"name":"mc-data-manager-fe","version":"v0.0.1","baseUrl":"http://mc-data-manager:3300","authType":"none","authUser":"","authPass":"","isActive":true}')
    reg_resp=$(curl -s -w "HTTPSTATUS:%{http_code}" -X POST \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        --data "$reg_body" \
        "$MC_IAM_MANAGER_HOST/api/mcmp-apis")
    reg_code=$(echo $reg_resp | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    if [ "$reg_code" = "201" ]; then
        echo "  ✓ mc-data-manager-fe registered"
    elif [ "$reg_code" = "409" ]; then
        echo "  ✓ mc-data-manager-fe already registered"
    else
        echo "  ✗ Failed to register mc-data-manager-fe (HTTP $reg_code)"
        return 1
    fi
    response=$(curl -s -w "HTTPSTATUS:%{http_code}" -X PUT \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        --data "{\"base_url\": \"${dm_public_url}\"}" \
        "$MC_IAM_MANAGER_HOST/api/mcmp-apis/name/mc-data-manager-fe")
    http_code=$(echo $response | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    response_body=$(echo $response | sed -e 's/HTTPSTATUS\:.*//g')
    if [ "$http_code" = "200" ]; then
        echo "  ✓ Updated mc-data-manager-fe baseurl: ${dm_public_url}"
    else
        print_response "  ✗ Failed to update mc-data-manager-fe (HTTP $http_code)" "$response_body"
        return 1
    fi

    # mc-application-manager-fe: register and update dedicated iframe nginx HTTPS proxy URL
    local am_public_url="${MC_APPLICATION_MANAGER_PUBLIC_HOST}"
    reg_body=$(printf '{"name":"mc-application-manager-fe","version":"v0.0.1","baseUrl":"http://mc-application-manager:18084","authType":"none","authUser":"","authPass":"","isActive":true}')
    reg_resp=$(curl -s -w "HTTPSTATUS:%{http_code}" -X POST \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        --data "$reg_body" \
        "$MC_IAM_MANAGER_HOST/api/mcmp-apis")
    reg_code=$(echo $reg_resp | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    if [ "$reg_code" = "201" ]; then
        echo "  ✓ mc-application-manager-fe registered"
    elif [ "$reg_code" = "409" ]; then
        echo "  ✓ mc-application-manager-fe already registered"
    else
        echo "  ✗ Failed to register mc-application-manager-fe (HTTP $reg_code)"
        return 1
    fi
    response=$(curl -s -w "HTTPSTATUS:%{http_code}" -X PUT \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        --data "{\"base_url\": \"${am_public_url}\"}" \
        "$MC_IAM_MANAGER_HOST/api/mcmp-apis/name/mc-application-manager-fe")
    http_code=$(echo $response | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    response_body=$(echo $response | sed -e 's/HTTPSTATUS\:.*//g')
    if [ "$http_code" = "200" ]; then
        echo "  ✓ Updated mc-application-manager-fe baseurl: ${am_public_url}"
    else
        print_response "  ✗ Failed to update mc-application-manager-fe (HTTP $http_code)" "$response_body"
        return 1
    fi

    # mc-observability-fe: register and update dedicated iframe nginx HTTPS proxy URL
    local obs_fe_public_url="${MC_OBSERVABILITY_FRONT_PUBLIC_HOST}"
    reg_body=$(printf '{"name":"mc-observability-fe","version":"v0.0.1","baseUrl":"http://mc-observability-front:18081","authType":"none","authUser":"","authPass":"","isActive":true}')
    reg_resp=$(curl -s -w "HTTPSTATUS:%{http_code}" -X POST \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        --data "$reg_body" \
        "$MC_IAM_MANAGER_HOST/api/mcmp-apis")
    reg_code=$(echo $reg_resp | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    if [ "$reg_code" = "201" ]; then
        echo "  ✓ mc-observability-fe registered"
    elif [ "$reg_code" = "409" ]; then
        echo "  ✓ mc-observability-fe already registered"
    else
        echo "  ✗ Failed to register mc-observability-fe (HTTP $reg_code)"
        return 1
    fi
    response=$(curl -s -w "HTTPSTATUS:%{http_code}" -X PUT \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        --data "{\"base_url\": \"${obs_fe_public_url}\"}" \
        "$MC_IAM_MANAGER_HOST/api/mcmp-apis/name/mc-observability-fe")
    http_code=$(echo $response | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    response_body=$(echo $response | sed -e 's/HTTPSTATUS\:.*//g')
    if [ "$http_code" = "200" ]; then
        echo "  ✓ Updated mc-observability-fe baseurl: ${obs_fe_public_url}"
    else
        print_response "  ✗ Failed to update mc-observability-fe (HTTP $http_code)" "$response_body"
        return 1
    fi

    # mc-web-console-front: the console's own public URL. The menu schema defaults
    # framework_service to this name (mcmp_menus), so iframe menus resolve their
    # host through it and fail with "service URL not found" if it is missing.
    local console_front_port="${MC_WEB_CONSOLE_FRONT_PORT:-3001}"
    local console_front_public_url="${MC_WEB_CONSOLE_FRONT_PUBLIC_HOST:-${public_scheme}://${MC_IAM_MANAGER_PUBLIC_DOMAIN}:${console_front_port}}"
    reg_body=$(printf '{"name":"mc-web-console-front","version":"v0.0.1","baseUrl":"http://mc-web-console-front:%s","authType":"none","authUser":"","authPass":"","isActive":true}' "${console_front_port}")
    reg_resp=$(curl -s -w "HTTPSTATUS:%{http_code}" -X POST \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        --data "$reg_body" \
        "$MC_IAM_MANAGER_HOST/api/mcmp-apis")
    reg_code=$(echo $reg_resp | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    if [ "$reg_code" = "201" ]; then
        echo "  ✓ mc-web-console-front registered"
    elif [ "$reg_code" = "409" ]; then
        echo "  ✓ mc-web-console-front already registered"
    else
        echo "  ✗ Failed to register mc-web-console-front (HTTP $reg_code)"
        return 1
    fi
    response=$(curl -s -w "HTTPSTATUS:%{http_code}" -X PUT \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        --data "{\"base_url\": \"${console_front_public_url}\"}" \
        "$MC_IAM_MANAGER_HOST/api/mcmp-apis/name/mc-web-console-front")
    http_code=$(echo $response | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    response_body=$(echo $response | sed -e 's/HTTPSTATUS\:.*//g')
    if [ "$http_code" = "200" ]; then
        echo "  ✓ Updated mc-web-console-front baseurl: ${console_front_public_url}"
    else
        print_response "  ✗ Failed to update mc-web-console-front (HTTP $http_code)" "$response_body"
        return 1
    fi

    echo "Public service URL update completed"
    return 0
}

init_cloud_resources() {
    echo "Initializing cloud resources..."
    response=$(curl -s -X POST \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: multipart/form-data' \
        --form "file=@./cloud-resource.yaml" \
        "$MC_IAM_MANAGER_HOST/api/resource/file/framework/all")
    print_response "Cloud resources initialization response" "$response"
    echo "Cloud resources initialized"
}

map_api_cloud_resources() {
    echo "Mapping API-Cloud resources..."
    response=$(curl -s -X POST \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        "$MC_IAM_MANAGER_HOST/api/resource/mapping/api-cloud")
    print_response "API-Cloud resources mapping response" "$response"
    echo "API-Cloud resources mapping completed"
}


init_aws_csp_config() {
    local ACCOUNT_ID="${MC_IAM_MANAGER_AWS_ACCOUNT_ID:-}"
    # AWS 기본 CSP 계정(aws-default)의 기본 리전(account_info.region). 최초 설정 때 계정을 만들 때만 쓴다.
    # 임시자격증명 요청에 region 이 없으면 mc-iam-manager 가 이 계정 값을 쓴다. 이후 변경은 API(PUT /api/csp-accounts/id/:id) 또는 Cloud SP 화면.
    local ACCOUNT_REGION="${MC_IAM_MANAGER_AWS_DEFAULT_REGION:-ap-northeast-2}"
    local DOMAIN="${MC_IAM_MANAGER_PUBLIC_DOMAIN:-}"
    local REALM="${MC_IAM_MANAGER_KEYCLOAK_REALM:-mciam}"
    local PREFIX="${MC_IAM_MANAGER_CSP_ROLE_PREFIX:-mciam}"
    local AUDIENCE="${MC_IAM_MANAGER_KEYCLOAK_OIDC_CLIENT_NAME:-}"

    # MC_IAM_MANAGER_AWS_ACCOUNT_ID 미설정 또는 placeholder이면 skip
    if [ -z "$ACCOUNT_ID" ] || [ "$ACCOUNT_ID" = "notyet" ]; then
        echo "  ⓘ MC_IAM_MANAGER_AWS_ACCOUNT_ID not configured — skipping AWS CSP setup"
        return 0
    fi
    # 값이 틀리면 잘못된 계정·Config 를 만들지 않고 skip (.env 는 최초 설정용, 이후 변경은 API)
    if ! [[ "$ACCOUNT_ID" =~ ^[0-9]{12}$ ]]; then
        echo "  ⚠️  skip: MC_IAM_MANAGER_AWS_ACCOUNT_ID ('$ACCOUNT_ID') is not a 12-digit AWS account ID — check .env"
        return 0
    fi
    if [ -z "$DOMAIN" ] || [ "$DOMAIN" = "localhost" ] || [[ "$DOMAIN" != *.* ]]; then
        echo "  ⚠️  skip: MC_IAM_MANAGER_PUBLIC_DOMAIN ('$DOMAIN') is empty or an internal host name — check .env"
        return 0
    fi

    local OIDC_PROVIDER_ARN="arn:aws:iam::${ACCOUNT_ID}:oidc-provider/${DOMAIN}/auth/realms/${REALM}"
    local ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/${PREFIX}-platformadmin"

    echo "  Account ID    : $ACCOUNT_ID"
    echo "  Region        : $ACCOUNT_REGION (CSP account default region)"
    echo "  OIDC Provider : $OIDC_PROVIDER_ARN"
    echo "  Mgmt Role     : $ROLE_ARN (IdP Config role_arn, not mapped to users)"

    # --- Step 1: mcmp_csp_accounts 생성 --- POST /api/csp-accounts
    # list-first 패턴: 기존 항목이 있으면 ID를 가져오고, 없으면 생성
    # (list 의 name 필터는 부분 일치라 이름이 정확히 같은 항목만 고른다. 기존 값은 갱신하지 않고 다르면 경고만)
    local ACCOUNT_DB_ID ACCOUNT_JSON http_code
    ACCOUNT_JSON=$(curl -s -X POST \
        -H "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        -H "Content-Type: application/json" \
        "$MC_IAM_MANAGER_HOST/api/csp-accounts/list" \
        -d "{\"name\":\"aws-default\",\"csp_type\":\"aws\"}" | jq -c 'if type == "array" then ([.[] | select(.name == "aws-default")][0] // empty) else empty end' 2>/dev/null)
    ACCOUNT_DB_ID=$(echo "$ACCOUNT_JSON" | jq -r '.id // empty' 2>/dev/null)

    if [ -z "$ACCOUNT_DB_ID" ]; then
        local account_resp account_body
        account_resp=$(curl -s -w "\n%{http_code}" -X POST \
            -H "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
            -H "Content-Type: application/json" \
            "$MC_IAM_MANAGER_HOST/api/csp-accounts" \
            -d "{\"name\":\"aws-default\",\"csp_type\":\"aws\",\"account_info\":{\"account_id\":\"${ACCOUNT_ID}\",\"region\":\"${ACCOUNT_REGION}\"}}")
        http_code=$(echo "$account_resp" | tail -1)
        account_body=$(echo "$account_resp" | sed '$d')
        if [ "$http_code" = "201" ] || [ "$http_code" = "200" ]; then
            echo "  ✓ CspAccount created"
            ACCOUNT_DB_ID=$(echo "$account_body" | jq -r '.id // empty' 2>/dev/null)
        else
            print_response "  ✗ CspAccount failed (HTTP $http_code)" "$account_body"
            return 1
        fi
    else
        echo "  ✓ CspAccount already exists (id=${ACCOUNT_DB_ID})"
        local existing_account_id
        existing_account_id=$(echo "$ACCOUNT_JSON" | jq -r '.account_info.account_id // empty' 2>/dev/null)
        if [ "$existing_account_id" != "$ACCOUNT_ID" ]; then
            echo "  ⚠️  CspAccount account_id ('$existing_account_id') differs from .env ('$ACCOUNT_ID') — not changed (update via API)"
        fi
        local existing_region
        existing_region=$(echo "$ACCOUNT_JSON" | jq -r '.account_info.region // empty' 2>/dev/null)
        if [ "$existing_region" != "$ACCOUNT_REGION" ]; then
            echo "  ⚠️  CspAccount region ('${existing_region:-none}') differs from .env ('$ACCOUNT_REGION') — not changed (update via PUT /api/csp-accounts/id/${ACCOUNT_DB_ID})"
        fi
    fi
    [ -z "$ACCOUNT_DB_ID" ] && { echo "  ✗ CspAccount ID not found"; return 1; }

    # --- Step 2: mcmp_csp_idp_configs 생성 (OIDC) --- POST /api/csp-idp-configs
    # list-first 패턴 (이름 정확히 일치, 기존 값은 갱신하지 않고 다르면 경고만)
    local IDP_CONFIG_ID IDP_JSON
    IDP_JSON=$(curl -s -X POST \
        -H "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        -H "Content-Type: application/json" \
        "$MC_IAM_MANAGER_HOST/api/csp-idp-configs/list" \
        -d "{\"name\":\"aws-oidc\",\"csp_account_id\":${ACCOUNT_DB_ID}}" | jq -c 'if type == "array" then ([.[] | select(.name == "aws-oidc")][0] // empty) else empty end' 2>/dev/null)
    IDP_CONFIG_ID=$(echo "$IDP_JSON" | jq -r '.id // empty' 2>/dev/null)

    if [ -z "$IDP_CONFIG_ID" ]; then
        local idp_body idp_resp
        idp_body=$(jq -n --argjson acc "$ACCOUNT_DB_ID" --arg role "$ROLE_ARN" --arg provider "$OIDC_PROVIDER_ARN" --arg aud "$AUDIENCE" \
            '{name: "aws-oidc", csp_account_id: $acc, auth_method: "OIDC",
              config: ({role_arn: $role, oidc_provider_arn: $provider} + (if $aud != "" then {audience: $aud} else {} end))}')
        idp_resp=$(curl -s -w "\n%{http_code}" -X POST \
            -H "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
            -H "Content-Type: application/json" \
            "$MC_IAM_MANAGER_HOST/api/csp-idp-configs" \
            -d "$idp_body")
        http_code=$(echo "$idp_resp" | tail -1)
        if [ "$http_code" = "201" ] || [ "$http_code" = "200" ]; then
            echo "  ✓ CspIdpConfig (OIDC) created"
            IDP_CONFIG_ID=$(echo "$idp_resp" | sed '$d' | jq -r '.id // empty' 2>/dev/null)
        else
            print_response "  ✗ CspIdpConfig failed (HTTP $http_code)" "$(echo "$idp_resp" | sed '$d')"
            return 1
        fi
    else
        echo "  ✓ CspIdpConfig already exists (id=${IDP_CONFIG_ID})"
        local existing_role existing_provider
        existing_role=$(echo "$IDP_JSON" | jq -r '.config.role_arn // empty' 2>/dev/null)
        existing_provider=$(echo "$IDP_JSON" | jq -r '.config.oidc_provider_arn // empty' 2>/dev/null)
        if [ "$existing_role" != "$ROLE_ARN" ] || [ "$existing_provider" != "$OIDC_PROVIDER_ARN" ]; then
            echo "  ⚠️  CspIdpConfig role_arn/oidc_provider_arn differ from .env — not changed (update via API)"
            echo "      existing: role_arn=$existing_role oidc_provider_arn=$existing_provider"
        fi
    fi
    [ -z "$IDP_CONFIG_ID" ] && { echo "  ✗ CspIdpConfig ID not found"; return 1; }

    # 관리용 Role(${PREFIX}-platformadmin, Config 의 role_arn)은 IAM 이 AWS 에 쓸 때 assume 하는 Role 이다.
    # 사용자 매핑 대상이 아니므로 CspRole 로 등록하거나 Master Role 에 매핑하지 않는다 (예전 Step 3·4, ADMINCLI-BUG-011).
    # IAM 은 관리용 Role 의 등록·매핑을 409 로 막는다.

    # --- Step 3: Master Role X → 대상 CSP Role mciam-X 매핑 — PUT /api/roles/id/{id} (cspRoles) ---
    # IAM 이 대상 CSP 에 mciam-X 가 있으면 등록 후 매핑, 없으면 Config 기반 신뢰 정책으로 생성 후 매핑한다(권한 정책은 붙이지 않음).
    # 이름은 X 만 보내고 mciam- 접두사는 IAM 이 붙인다(PREFIX 가 mciam 이 아니어도 이중 접두사 없음).
    # 기존 Sub 에 csp 를 더하고 description 은 유지한다. 다시 실행하면 unchanged. 항목 실패는 경고만 하고 계속한다.
    local roles_csv="${MC_IAM_MANAGER_PREDEFINED_ROLE:-admin,operator,viewer,billadmin,billviewer}"
    local role_name role_json role_id put_body put_resp put_code put_out
    IFS=',' read -ra CSP_MAPPED_ROLES <<< "$roles_csv"
    for role_name in "${CSP_MAPPED_ROLES[@]}"; do
        role_name="$(echo "$role_name" | xargs)"
        [ -z "$role_name" ] && continue
        role_json=$(curl -s -X POST \
            -H "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
            -H "Content-Type: application/json" \
            "$MC_IAM_MANAGER_HOST/api/roles/list" \
            -d "{\"roleName\":\"${role_name}\"}" | jq -c --arg n "$role_name" 'if type == "array" then ([.[] | select(.name == $n)][0] // empty) else empty end' 2>/dev/null)
        role_id=$(echo "$role_json" | jq -r '.id // empty' 2>/dev/null)
        if [ -z "$role_id" ]; then
            echo "  ⓘ Role '${role_name}' not found, skipping"
            continue
        fi
        put_body=$(echo "$role_json" | jq -c --arg n "$role_name" --argjson cfg "$IDP_CONFIG_ID" \
            '{name: .name, description: (.description // ""), parentId: .parent_id,
              roleTypes: (([.role_subs[]?.role_type] + ["csp"]) | unique),
              cspRoles: [{cspRoleName: $n, cspType: "aws", authMethod: "OIDC", cspIdpConfigId: $cfg}]}')
        put_resp=$(curl -s -w "\n%{http_code}" -X PUT \
            -H "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
            -H "Content-Type: application/json" \
            "$MC_IAM_MANAGER_HOST/api/roles/id/${role_id}" \
            -d "$put_body")
        put_code=$(echo "$put_resp" | tail -1)
        put_out=$(echo "$put_resp" | sed '$d')
        if [ "$put_code" != "200" ]; then
            print_response "  ⚠️  ${role_name}: CSP role mapping request failed (HTTP $put_code)" "$put_out"
            continue
        fi
        echo "$put_out" | jq -r --arg n "$role_name" '.cspRoleResults[]? |
            if .result == "failed" then "  ⚠️  \($n) → \(.cspRoleName): not mapped (\(.errorCode // "error")): \(.error // "")"
            else "  ✓ \($n) → \(.cspRoleName): \(.result)" end' 2>/dev/null | mask_secrets
    done
    return 0
}


map_workspace_csp_roles() {
    echo "Mapping workspace roles to CSP IAM roles..."
    response=$(curl -s -X POST \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        "$MC_IAM_MANAGER_HOST/api/workspace-roles/csp-mapping")
    print_response "Workspace-CSP role mapping response" "$response"
    echo "Workspace-CSP role mapping completed"
}


sync_projects() {
    echo "=== Starting Project Sync Process ==="
    echo "Target URL: $MC_IAM_MANAGER_HOST/api/setup/sync-projects"
    
    # Check mc-infra-manager availability
    echo "Checking mc-infra-manager availability..."
    infra_response=$(curl -s -w "HTTPSTATUS:%{http_code}" "http://mc-infra-manager:1323/tumblebug/readyz")
    infra_http_code=$(echo $infra_response | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    infra_body=$(echo $infra_response | sed -e 's/HTTPSTATUS\:.*//g')
    
    echo "mc-infra-manager health check - HTTP Status: $infra_http_code"
    print_response "mc-infra-manager health check - Response" "$infra_body"
    
    if [ "$infra_http_code" != "200" ]; then
        echo "ERROR: mc-infra-manager is not healthy (HTTP $infra_http_code)"
        echo "This may cause project sync to fail"
    fi
    
    # Make project sync request
    echo "Making project sync request..."
    response=$(curl -s -w "HTTPSTATUS:%{http_code}" -X POST \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        "$MC_IAM_MANAGER_HOST/api/setup/sync-projects")
    
    # Split HTTP status code and response body
    http_code=$(echo $response | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    response_body=$(echo $response | sed -e 's/HTTPSTATUS\:.*//g')
    
    echo "Project sync HTTP Status: $http_code"
    print_response "Project sync Response Body" "$response_body"
    
    # Validate response
    if [ $? -ne 0 ]; then
        echo "ERROR: Failed to make request to project sync API"
        echo "curl exit code: $?"
        return 1
    fi
    
    # Check HTTP status code
    if [ "$http_code" != "200" ]; then
        echo "ERROR: Project sync failed with HTTP status $http_code"
        return 1
    fi
    
    # Validate JSON response
    if ! echo "$response_body" | jq . > /dev/null 2>&1; then
        echo "ERROR: Invalid JSON response from project sync API"
        print_response "Raw response" "$response_body"
        return 1
    fi
    
    # Check success
    if echo "$response_body" | jq -e '.error' > /dev/null 2>&1; then
        echo "ERROR: Project sync failed with error in response"
        echo "Error details:"
        print_response "Error" "$response_body"
        return 1
    fi
    
    # Print detailed info on success
    echo "✓ Project sync completed successfully"
    echo "Response details:"
    print_response "Response" "$response_body"
    return 0
}

# Ensure the OIDC client used for CSP temporary credential issuance (MC_IAM_MANAGER_KEYCLOAK_OIDC_CLIENT_NAME).
# mc-iam-manager creates it in /api/initial-admin; this is also checked here for older images and existing installs.
# - Create if missing: confidential, Service accounts ON, Direct access grants ON, Standard flow OFF,
#   secret=MC_IAM_MANAGER_KEYCLOAK_OIDC_CLIENT_SECRET
# - Add an audience mapper (client itself in access token aud) if missing, to match the AWS OIDC Provider audience
# - Other settings of an existing client are left untouched. Idempotent.
ensure_oidc_client() {
    echo "=== Ensuring Keycloak OIDC Client ==="

    OIDC_CLIENT="$MC_IAM_MANAGER_KEYCLOAK_OIDC_CLIENT_NAME"
    if [ -z "$OIDC_CLIENT" ] || [ -z "$MC_IAM_MANAGER_KEYCLOAK_OIDC_CLIENT_SECRET" ]; then
        echo "ERROR: MC_IAM_MANAGER_KEYCLOAK_OIDC_CLIENT_NAME / MC_IAM_MANAGER_KEYCLOAK_OIDC_CLIENT_SECRET is not set"
        return 1
    fi

    KC_ADMIN_TOKEN=$(curl -s -X POST \
        "${MC_IAM_MANAGER_KEYCLOAK_HOST}/realms/master/protocol/openid-connect/token" \
        -H "Content-Type: application/x-www-form-urlencoded" \
        -d "grant_type=password" \
        -d "client_id=admin-cli" \
        --data-urlencode "username=${MC_IAM_MANAGER_KEYCLOAK_ADMIN}" \
        --data-urlencode "password=${MC_IAM_MANAGER_KEYCLOAK_ADMIN_PASSWORD}" \
        | jq -r '.access_token' 2>/dev/null)

    if [ -z "$KC_ADMIN_TOKEN" ] || [ "$KC_ADMIN_TOKEN" = "null" ]; then
        echo "ERROR: Failed to obtain Keycloak admin token"
        return 1
    fi

    KC_ADMIN_URL="${MC_IAM_MANAGER_KEYCLOAK_HOST}/admin/realms/${MC_IAM_MANAGER_KEYCLOAK_REALM}"

    AUD_MAPPER=$(jq -n --arg c "$OIDC_CLIENT" '{
        name: "aud-mciam-oidc-Client",
        protocol: "openid-connect",
        protocolMapper: "oidc-audience-mapper",
        config: {"included.client.audience": $c, "id.token.claim": "false", "access.token.claim": "true"}
    }')

    CLIENT_JSON=$(curl -s "${KC_ADMIN_URL}/clients?clientId=${OIDC_CLIENT}" \
        -H "Authorization: Bearer ${KC_ADMIN_TOKEN}")
    CLIENT_ID=$(echo "$CLIENT_JSON" | jq -r '.[0].id // empty' 2>/dev/null)

    if [ -z "$CLIENT_ID" ]; then
        BODY=$(jq -n --arg c "$OIDC_CLIENT" --arg s "$MC_IAM_MANAGER_KEYCLOAK_OIDC_CLIENT_SECRET" --argjson m "$AUD_MAPPER" '{
            clientId: $c, name: $c, protocol: "openid-connect", enabled: true,
            publicClient: false, clientAuthenticatorType: "client-secret", secret: $s,
            serviceAccountsEnabled: true, directAccessGrantsEnabled: true,
            standardFlowEnabled: false, implicitFlowEnabled: false,
            protocolMappers: [$m]
        }')
        HTTP=$(curl -s -o /dev/null -w "%{http_code}" -X POST "${KC_ADMIN_URL}/clients" \
            -H "Authorization: Bearer ${KC_ADMIN_TOKEN}" \
            -H "Content-Type: application/json" \
            -d "$BODY")
        if [ "$HTTP" = "201" ]; then
            echo "  ✓ Created: $OIDC_CLIENT (confidential, service accounts, direct access grants, audience mapper)"
            return 0
        fi
        echo "  ✗ Failed to create $OIDC_CLIENT (HTTP $HTTP)"
        return 1
    fi

    echo "  ✓ Exists: $OIDC_CLIENT"
    HAS_MAPPER=$(echo "$CLIENT_JSON" | jq --arg c "$OIDC_CLIENT" '[.[0].protocolMappers[]? | select(.protocolMapper == "oidc-audience-mapper" and .config["included.client.audience"] == $c and .config["access.token.claim"] == "true")] | length')
    if [ "$HAS_MAPPER" = "0" ]; then
        HTTP=$(curl -s -o /dev/null -w "%{http_code}" -X POST \
            "${KC_ADMIN_URL}/clients/${CLIENT_ID}/protocol-mappers/models" \
            -H "Authorization: Bearer ${KC_ADMIN_TOKEN}" \
            -H "Content-Type: application/json" \
            -d "$AUD_MAPPER")
        if [ "$HTTP" = "201" ]; then
            echo "  ✓ Added audience mapper to $OIDC_CLIENT"
        else
            echo "  ✗ Failed to add audience mapper to $OIDC_CLIENT (HTTP $HTTP)"
            return 1
        fi
    fi

    CURRENT_SECRET=$(curl -s "${KC_ADMIN_URL}/clients/${CLIENT_ID}/client-secret" \
        -H "Authorization: Bearer ${KC_ADMIN_TOKEN}" | jq -r '.value // empty')
    if [ "$CURRENT_SECRET" != "$MC_IAM_MANAGER_KEYCLOAK_OIDC_CLIENT_SECRET" ]; then
        echo "  ⚠️  $OIDC_CLIENT secret differs from MC_IAM_MANAGER_KEYCLOAK_OIDC_CLIENT_SECRET (not changed)"
    fi
    return 0
}

configure_keycloak_client_uris() {
    echo "=== Configuring Keycloak Client Redirect URIs ==="

    if [ -z "$MC_IAM_MANAGER_PUBLIC_HOST" ]; then
        echo "ERROR: MC_IAM_MANAGER_PUBLIC_HOST is not set — cannot configure redirect URIs"
        return 1
    fi

    PUBLIC_HOST="$MC_IAM_MANAGER_PUBLIC_HOST"
    echo "Public host: $PUBLIC_HOST"

    # Obtain Keycloak admin token
    KC_ADMIN_TOKEN=$(curl -s -X POST \
        "${MC_IAM_MANAGER_KEYCLOAK_HOST}/realms/master/protocol/openid-connect/token" \
        -H "Content-Type: application/x-www-form-urlencoded" \
        -d "grant_type=password" \
        -d "client_id=admin-cli" \
        -d "username=${MC_IAM_MANAGER_KEYCLOAK_ADMIN}" \
        -d "password=${MC_IAM_MANAGER_KEYCLOAK_ADMIN_PASSWORD}" \
        | jq -r '.access_token' 2>/dev/null)

    if [ -z "$KC_ADMIN_TOKEN" ] || [ "$KC_ADMIN_TOKEN" = "null" ]; then
        echo "ERROR: Failed to obtain Keycloak admin token"
        return 1
    fi
    echo "  ✓ Keycloak admin token obtained"

    KC_ADMIN_URL="${MC_IAM_MANAGER_KEYCLOAK_HOST}/admin/realms/${MC_IAM_MANAGER_KEYCLOAK_REALM}"

    # Configure both mciamClient and mciam-oidc-Client
    for CLIENT_NAME in "$MC_IAM_MANAGER_KEYCLOAK_CLIENT_NAME" "$MC_IAM_MANAGER_KEYCLOAK_OIDC_CLIENT_NAME"; do
        [ -z "$CLIENT_NAME" ] && continue

        # Look up client ID (UUID)
        CLIENT_ID=$(curl -s \
            "${KC_ADMIN_URL}/clients?clientId=${CLIENT_NAME}" \
            -H "Authorization: Bearer ${KC_ADMIN_TOKEN}" \
            | jq -r '.[0].id' 2>/dev/null)

        if [ -z "$CLIENT_ID" ] || [ "$CLIENT_ID" = "null" ]; then
            echo "  ⚠️  Client not found: $CLIENT_NAME — skipping"
            continue
        fi

        # Fetch current client config, then update redirect URI
        CURRENT=$(curl -s "${KC_ADMIN_URL}/clients/${CLIENT_ID}" \
            -H "Authorization: Bearer ${KC_ADMIN_TOKEN}")

        UPDATED=$(echo "$CURRENT" | jq \
            --arg h "$PUBLIC_HOST" \
            '.rootUrl = $h | .baseUrl = $h | .redirectUris = [$h + "/*"] | .webOrigins = [$h]')

        HTTP=$(curl -s -o /dev/null -w "%{http_code}" -X PUT \
            "${KC_ADMIN_URL}/clients/${CLIENT_ID}" \
            -H "Authorization: Bearer ${KC_ADMIN_TOKEN}" \
            -H "Content-Type: application/json" \
            -d "$UPDATED")

        if [ "$HTTP" = "204" ]; then
            echo "  ✓ Updated: $CLIENT_NAME → redirectUris=[${PUBLIC_HOST}/*]"
        else
            echo "  ✗ Failed to update $CLIENT_NAME (HTTP $HTTP)"
        fi
    done
    return 0
}

map_workspace_projects() {
    echo "Getting workspace list..."
    
    # Get workspace list
    workspace_response=$(curl -s -X POST \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        --data '{}' \
        "$MC_IAM_MANAGER_HOST/api/workspaces/list")
    
    # Validate response
    if [ $? -ne 0 ]; then
        echo "ERROR: Failed to get workspace list"
        return 1
    fi
    
    print_response "Workspace list response" "$workspace_response"
    
    # Extract first workspace ID
    workspace_id=$(echo "$workspace_response" | jq -r '.[0].id // empty')
    
    if [ -z "$workspace_id" ] || [ "$workspace_id" = "null" ]; then
        echo "ERROR: No workspace found or failed to extract workspace ID"
        return 1
    fi
    
    echo "Using workspace ID: $workspace_id"
    
    # Get project list
    echo "Getting project list..."
    project_response=$(curl -s -X POST \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        --data '{}' \
        "$MC_IAM_MANAGER_HOST/api/projects/list")
    
    # Validate response
    if [ $? -ne 0 ]; then
        echo "ERROR: Failed to get project list"
        return 1
    fi
    
    print_response "Project list response" "$project_response"
    
    # Extract all project IDs (convert to strings)
    project_ids=$(echo "$project_response" | jq -r '[.[].id | tostring]')
    
    if [ -z "$project_ids" ] || [ "$project_ids" = "[]" ]; then
        echo "WARNING: No projects found to assign to workspace"
        return 0
    fi
    
    echo "Found project IDs: $project_ids"
    
    # Map all projects to workspace
    json_data=$(jq -n --arg workspace_id "$workspace_id" --argjson project_ids "$project_ids" \
        '{workspaceId: $workspace_id, projectIds: $project_ids}')
    
    response=$(curl -s -w "HTTPSTATUS:%{http_code}" -X POST \
        --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
        --header 'Content-Type: application/json' \
        --data "$json_data" \
        "$MC_IAM_MANAGER_HOST/api/workspaces/assign/projects")
    
    # Split HTTP status code and response body
    http_code=$(echo $response | tr -d '\n' | sed -e 's/.*HTTPSTATUS://')
    response_body=$(echo $response | sed -e 's/HTTPSTATUS\:.*//g')
    
    echo "Workspace-Project mapping HTTP Status: $http_code"
    print_response "Workspace-Project mapping Response Body" "$response_body"
    
    # Validate response
    if [ $? -ne 0 ]; then
        echo "ERROR: Failed to make request to workspace-project mapping API"
        echo "curl exit code: $?"
        return 1
    fi
    
    # Check HTTP status code
    if [ "$http_code" != "200" ]; then
        echo "ERROR: Workspace-project mapping failed with HTTP status $http_code"
        return 1
    fi
    
    # Validate JSON response
    if ! echo "$response_body" | jq . > /dev/null 2>&1; then
        echo "ERROR: Invalid JSON response from workspace-project mapping API"
        print_response "Raw response" "$response_body"
        return 1
    fi
    
    # Check success
    if echo "$response_body" | jq -e '.error' > /dev/null 2>&1; then
        echo "ERROR: Workspace-project mapping failed with error in response"
        echo "Error details:"
        print_response "Error" "$response_body"
        return 1
    fi
    
    echo "Workspace-Project mapping completed for workspace ID: $workspace_id"
    return 0
}

# add_sample_userrole_mapping() {
#     echo "Adding test users..."

#     #admin
#     role_id="1"
#     #platform admin user
#     user_id="1"
#     role_type="platform"
#     # ws01
#     workspace_id="1"

#     json_data=$(jq -n --arg role_id "$role_id" --arg user_id "$user_id" --arg role_type "$role_type" --arg workspace_id "$workspace_id" \
#         '{role_id: $role_id, user_id: $user_id, role_type: $role_type, workspace_id: $workspace_id}')
#     response=$(curl -s -X POST \
#         --header "Authorization: Bearer $MC_IAM_MANAGER_PLATFORMADMIN_ACCESSTOKEN" \
#         --header 'Content-Type: application/json' \
#         --data "$json_data" \
#         "$MC_IAM_MANAGER_HOST_FOR_INIT/api/roles/assign/platform-role")

#     # Validate response
#     if [ $? -ne 0 ]; then
#         echo "ERROR: Failed to sync projects"
#         return 1
#     fi
    
#     echo "Test user addition response: $response"


#     echo "Test user addition completed"
#     return 0
# }

# Run automated setup
echo "Starting automated setup process..."
auto_setup

# Exit after automated setup completes
if [ $? -eq 0 ]; then
    echo "Setup completed successfully!"
    exit 0
else
    echo "Setup failed with errors!"
    exit 1
fi 