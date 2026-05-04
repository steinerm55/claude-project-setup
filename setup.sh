#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_DIR="$SCRIPT_DIR/templates"

# --- Argument Parsing ---

MODE="detect"
TARGET_DIR="."

usage() {
    echo "Usage: $0 [--mode pilot|bare] [target-dir]"
    echo ""
    echo "Options:"
    echo "  --mode pilot   Initialize for Pilot (assumes Pilot installed)"
    echo "  --mode bare    Initialize for bare Claude Code"
    echo "  (default)      Auto-detect based on 'pilot' command availability"
    echo ""
    echo "  target-dir     Directory to initialize (default: current directory)"
    exit 1
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --mode)
            MODE="${2:-}"
            [[ "$MODE" =~ ^(pilot|bare|detect)$ ]] || { echo "Error: mode must be pilot, bare, or detect"; exit 1; }
            shift 2
            ;;
        --help|-h)
            usage
            ;;
        *)
            TARGET_DIR="$1"
            shift
            ;;
    esac
done

# Resolve mode
if [[ "$MODE" == "detect" ]]; then
    if command -v pilot &>/dev/null; then
        MODE="pilot"
    else
        MODE="bare"
    fi
fi

# Resolve target to absolute path
TARGET_DIR="$(cd "$TARGET_DIR" 2>/dev/null && pwd)" || { echo "Error: directory not found: $TARGET_DIR"; exit 1; }

echo "Setting up Claude Code in: $TARGET_DIR (mode: $MODE)"

# --- Directory Structure ---

mkdir -p "$TARGET_DIR/.claude/rules" "$TARGET_DIR/.claude/skills"

if [[ ! -f "$TARGET_DIR/.claude/settings.json" ]]; then
    echo '{}' > "$TARGET_DIR/.claude/settings.json"
fi

# --- Project Name Resolution ---

resolve_project_name() {
    local dir="$1"

    # 1. package.json
    if [[ -f "$dir/package.json" ]]; then
        local name
        name=$(grep -m1 '"name"' "$dir/package.json" | sed 's/.*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' 2>/dev/null)
        if [[ -n "${name:-}" ]]; then echo "$name"; return; fi
    fi

    # 2. pyproject.toml
    if [[ -f "$dir/pyproject.toml" ]]; then
        local name
        name=$(sed -n '/^\[project\]/,/^\[/{s/^name[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p;}' "$dir/pyproject.toml" 2>/dev/null)
        if [[ -n "${name:-}" ]]; then echo "$name"; return; fi
        # Also try [tool.poetry]
        name=$(sed -n '/^\[tool\.poetry\]/,/^\[/{s/^name[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p;}' "$dir/pyproject.toml" 2>/dev/null)
        if [[ -n "${name:-}" ]]; then echo "$name"; return; fi
    fi

    # 3. Cargo.toml
    if [[ -f "$dir/Cargo.toml" ]]; then
        local name
        name=$(sed -n '/^\[package\]/,/^\[/{s/^name[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p;}' "$dir/Cargo.toml" 2>/dev/null)
        if [[ -n "${name:-}" ]]; then echo "$name"; return; fi
    fi

    # 4. go.mod
    if [[ -f "$dir/go.mod" ]]; then
        local name
        name=$(head -1 "$dir/go.mod" | sed 's/^module[[:space:]]*//' 2>/dev/null)
        if [[ -n "${name:-}" ]]; then echo "${name##*/}"; return; fi
    fi

    # 5. Git remote
    if git -C "$dir" rev-parse --is-inside-work-tree &>/dev/null; then
        local url
        url=$(git -C "$dir" remote get-url origin 2>/dev/null)
        if [[ -n "${url:-}" ]]; then
            local name
            name=$(basename "$url" .git)
            if [[ -n "${name:-}" ]]; then echo "$name"; return; fi
        fi
    fi

    # 6. Directory basename
    basename "$dir"
}

PROJECT_NAME=$(resolve_project_name "$TARGET_DIR")

# --- Tech Stack Detection ---

detect_tech_stack() {
    local dir="$1"
    local stack=()

    # Node.js / JavaScript / TypeScript
    if [[ -f "$dir/package.json" ]]; then
        stack+=("- **Runtime**: Node.js")

        # Detect TypeScript
        if [[ -f "$dir/tsconfig.json" ]] || grep -q '"typescript"' "$dir/package.json" 2>/dev/null; then
            stack+=("- **Language**: TypeScript")
        else
            stack+=("- **Language**: JavaScript")
        fi

        # Package manager
        if [[ -f "$dir/bun.lockb" ]] || [[ -f "$dir/bun.lock" ]]; then
            stack+=("- **Package manager**: bun")
        elif [[ -f "$dir/pnpm-lock.yaml" ]]; then
            stack+=("- **Package manager**: pnpm")
        elif [[ -f "$dir/yarn.lock" ]]; then
            stack+=("- **Package manager**: yarn")
        else
            stack+=("- **Package manager**: npm")
        fi

        # Framework detection from dependencies
        local deps=""
        if [[ -f "$dir/package.json" ]]; then
            deps=$(cat "$dir/package.json")
        fi

        if echo "$deps" | grep -q '"next"'; then
            stack+=("- **Framework**: Next.js")
        elif echo "$deps" | grep -q '"nuxt"'; then
            stack+=("- **Framework**: Nuxt")
        elif echo "$deps" | grep -q '"@angular/core"'; then
            stack+=("- **Framework**: Angular")
        elif echo "$deps" | grep -q '"svelte"'; then
            stack+=("- **Framework**: Svelte")
        elif echo "$deps" | grep -q '"react"'; then
            stack+=("- **Framework**: React")
        elif echo "$deps" | grep -q '"vue"'; then
            stack+=("- **Framework**: Vue")
        elif echo "$deps" | grep -q '"express"'; then
            stack+=("- **Framework**: Express")
        elif echo "$deps" | grep -q '"fastify"'; then
            stack+=("- **Framework**: Fastify")
        elif echo "$deps" | grep -q '"hono"'; then
            stack+=("- **Framework**: Hono")
        fi

        # Database from deps
        if echo "$deps" | grep -q '"prisma"'; then
            stack+=("- **ORM**: Prisma")
        elif echo "$deps" | grep -q '"drizzle-orm"'; then
            stack+=("- **ORM**: Drizzle")
        elif echo "$deps" | grep -q '"typeorm"'; then
            stack+=("- **ORM**: TypeORM")
        elif echo "$deps" | grep -q '"mongoose"'; then
            stack+=("- **Database**: MongoDB (Mongoose)")
        elif echo "$deps" | grep -q '"@supabase/supabase-js"'; then
            stack+=("- **Database**: Supabase")
        fi

        # Testing
        if echo "$deps" | grep -q '"vitest"'; then
            stack+=("- **Testing**: Vitest")
        elif echo "$deps" | grep -q '"jest"'; then
            stack+=("- **Testing**: Jest")
        elif echo "$deps" | grep -q '"playwright"'; then
            stack+=("- **E2E Testing**: Playwright")
        fi
    fi

    # Python
    if [[ -f "$dir/pyproject.toml" ]] || [[ -f "$dir/setup.py" ]] || [[ -f "$dir/requirements.txt" ]]; then
        stack+=("- **Language**: Python")

        # Package manager
        if [[ -f "$dir/uv.lock" ]] || grep -q '\[tool\.uv\]' "$dir/pyproject.toml" 2>/dev/null; then
            stack+=("- **Package manager**: uv")
        elif [[ -f "$dir/Pipfile" ]]; then
            stack+=("- **Package manager**: pipenv")
        elif [[ -f "$dir/poetry.lock" ]]; then
            stack+=("- **Package manager**: poetry")
        else
            stack+=("- **Package manager**: pip")
        fi

        # Framework detection
        local pydeps=""
        if [[ -f "$dir/requirements.txt" ]]; then
            pydeps=$(cat "$dir/requirements.txt" 2>/dev/null)
        fi
        if [[ -f "$dir/pyproject.toml" ]]; then
            pydeps="$pydeps $(cat "$dir/pyproject.toml" 2>/dev/null)"
        fi

        if echo "$pydeps" | grep -qi 'django'; then
            stack+=("- **Framework**: Django")
        elif echo "$pydeps" | grep -qi 'flask'; then
            stack+=("- **Framework**: Flask")
        elif echo "$pydeps" | grep -qi 'fastapi'; then
            stack+=("- **Framework**: FastAPI")
        elif echo "$pydeps" | grep -qi 'frappe'; then
            stack+=("- **Framework**: Frappe")
        fi

        # Testing
        if echo "$pydeps" | grep -qi 'pytest'; then
            stack+=("- **Testing**: pytest")
        fi

        # ORM
        if echo "$pydeps" | grep -qi 'sqlalchemy'; then
            stack+=("- **ORM**: SQLAlchemy")
        elif echo "$pydeps" | grep -qi 'sqlmodel'; then
            stack+=("- **ORM**: SQLModel")
        fi
    fi

    # Rust
    if [[ -f "$dir/Cargo.toml" ]]; then
        stack+=("- **Language**: Rust")
        stack+=("- **Package manager**: cargo")
    fi

    # Go
    if [[ -f "$dir/go.mod" ]]; then
        stack+=("- **Language**: Go")
        stack+=("- **Package manager**: go modules")
    fi

    # .NET / C#
    if compgen -G "$dir/*.sln" >/dev/null 2>&1 || compgen -G "$dir/*.csproj" >/dev/null 2>&1; then
        stack+=("- **Language**: C# / .NET")
        stack+=("- **Package manager**: NuGet")
    fi

    # Frappe / ERPNext
    if [[ -f "$dir/frappe-bench.conf" ]] || [[ -d "$dir/sites" && -f "$dir/sites/common_site_config.json" ]]; then
        stack+=("- **Framework**: Frappe / ERPNext")
    fi

    # Docker
    if [[ -f "$dir/docker-compose.yml" ]] || [[ -f "$dir/docker-compose.yaml" ]] || [[ -f "$dir/compose.yml" ]] || [[ -f "$dir/compose.yaml" ]]; then
        stack+=("- **Containerization**: Docker Compose")
    elif [[ -f "$dir/Dockerfile" ]]; then
        stack+=("- **Containerization**: Docker")
    fi

    # CI/CD
    if [[ -d "$dir/.github/workflows" ]]; then
        stack+=("- **CI/CD**: GitHub Actions")
    elif [[ -f "$dir/.gitlab-ci.yml" ]]; then
        stack+=("- **CI/CD**: GitLab CI")
    fi

    if [[ ${#stack[@]} -eq 0 ]]; then
        echo "<!-- No tech stack detected. Fill in manually. -->"
    else
        printf '%s\n' "${stack[@]}"
    fi
}

TECH_STACK=$(detect_tech_stack "$TARGET_DIR")

# --- Project Structure ---

detect_project_structure() {
    local dir="$1"
    local structure=()

    # Map common directory names to descriptions
    declare -A dir_descriptions=(
        [src]="Source code"
        [lib]="Library / shared modules"
        [app]="Application entry point"
        [apps]="Application modules"
        [pages]="Page components / routes"
        [components]="UI components"
        [public]="Static assets"
        [static]="Static files"
        [assets]="Asset files"
        [styles]="Stylesheets"
        [api]="API routes / handlers"
        [server]="Server-side code"
        [client]="Client-side code"
        [config]="Configuration files"
        [scripts]="Build / utility scripts"
        [test]="Tests"
        [tests]="Tests"
        [__tests__]="Tests"
        [spec]="Test specifications"
        [docs]="Documentation"
        [doc]="Documentation"
        [migrations]="Database migrations"
        [models]="Data models"
        [views]="View templates / handlers"
        [controllers]="Request controllers"
        [services]="Business logic / services"
        [middleware]="Middleware"
        [utils]="Utility functions"
        [helpers]="Helper functions"
        [hooks]="Hook definitions"
        [types]="Type definitions"
        [interfaces]="Interface definitions"
        [fixtures]="Test fixtures"
        [templates]="Template files"
        [dist]="Build output"
        [build]="Build output"
        [out]="Build output"
        [.github]="GitHub config (Actions, templates)"
        [prisma]="Prisma schema and migrations"
        [supabase]="Supabase configuration"
        [docker]="Docker configuration"
        [deploy]="Deployment configuration"
        [infra]="Infrastructure configuration"
        [terraform]="Terraform IaC"
        [ansible]="Ansible playbooks"
        [k8s]="Kubernetes manifests"
        [kubernetes]="Kubernetes manifests"
        [sites]="Frappe sites"
        [patches]="Data migration patches"
        [bench]="Bench configuration"
    )

    # Scan top-level directories
    while IFS= read -r entry; do
        local name
        name=$(basename "$entry")

        # Skip hidden dirs (except .github) and node_modules
        if [[ "$name" == node_modules ]] || [[ "$name" == .git ]] || [[ "$name" == __pycache__ ]]; then
            continue
        fi
        if [[ "$name" == .* && "$name" != ".github" ]]; then
            continue
        fi

        local desc="${dir_descriptions[$name]:-}"
        if [[ -n "$desc" ]]; then
            structure+=("- \`$name/\` — $desc")
        else
            structure+=("- \`$name/\`")
        fi
    done < <(find "$dir" -maxdepth 1 -mindepth 1 -type d | sort)

    if [[ ${#structure[@]} -eq 0 ]]; then
        echo "<!-- No directories found. Fill in as the project grows. -->"
    else
        printf '%s\n' "${structure[@]}"
    fi
}

PROJECT_STRUCTURE=$(detect_project_structure "$TARGET_DIR")

# --- Development Commands ---

detect_dev_commands() {
    local dir="$1"
    local commands=()

    # From package.json scripts
    if [[ -f "$dir/package.json" ]]; then
        # Detect runner
        local runner="npm run"
        if [[ -f "$dir/bun.lockb" ]] || [[ -f "$dir/bun.lock" ]]; then
            runner="bun run"
        elif [[ -f "$dir/pnpm-lock.yaml" ]]; then
            runner="pnpm"
        elif [[ -f "$dir/yarn.lock" ]]; then
            runner="yarn"
        fi

        # Extract known script names
        local scripts
        scripts=$(grep -oP '"(dev|build|test|start|lint|format|typecheck|check|preview|deploy|migrate|seed|generate|db:push|db:migrate|prisma:generate)"' "$dir/package.json" 2>/dev/null | tr -d '"' | sort -u)

        if [[ -n "$scripts" ]]; then
            commands+=("### Node.js Scripts")
            commands+=("")
            commands+=('```bash')
            while IFS= read -r script; do
                [[ -z "$script" ]] && continue
                commands+=("$runner $script")
            done <<< "$scripts"
            commands+=('```')
        fi
    fi

    # From Makefile
    if [[ -f "$dir/Makefile" ]]; then
        local targets
        targets=$(grep -oP '^[a-zA-Z_-]+(?=:)' "$dir/Makefile" 2>/dev/null | grep -v '^\.' | head -15)

        if [[ -n "$targets" ]]; then
            commands+=("")
            commands+=("### Make Targets")
            commands+=("")
            commands+=('```bash')
            while IFS= read -r target; do
                [[ -z "$target" ]] && continue
                commands+=("make $target")
            done <<< "$targets"
            commands+=('```')
        fi
    fi

    # Python
    if [[ -f "$dir/pyproject.toml" ]] || [[ -f "$dir/setup.py" ]] || [[ -f "$dir/requirements.txt" ]]; then
        local py_runner="python"
        if [[ -f "$dir/uv.lock" ]] || grep -q '\[tool\.uv\]' "$dir/pyproject.toml" 2>/dev/null; then
            py_runner="uv run"
        elif [[ -f "$dir/Pipfile" ]]; then
            py_runner="pipenv run"
        elif [[ -f "$dir/poetry.lock" ]]; then
            py_runner="poetry run"
        fi

        commands+=("")
        commands+=("### Python")
        commands+=("")
        commands+=('```bash')

        # Install
        if [[ "$py_runner" == "uv run" ]]; then
            commands+=("uv sync                    # Install dependencies")
        elif [[ "$py_runner" == "pipenv run" ]]; then
            commands+=("pipenv install             # Install dependencies")
        elif [[ "$py_runner" == "poetry run" ]]; then
            commands+=("poetry install             # Install dependencies")
        else
            commands+=("pip install -r requirements.txt  # Install dependencies")
        fi

        # Test
        if grep -qi 'pytest' "$dir/pyproject.toml" 2>/dev/null || grep -qi 'pytest' "$dir/requirements.txt" 2>/dev/null; then
            commands+=("$py_runner pytest              # Run tests")
        fi

        # Detect entry point scripts in pyproject.toml
        if [[ -f "$dir/pyproject.toml" ]]; then
            local entry
            entry=$(sed -n '/^\[project\.scripts\]/,/^\[/{s/^\([a-zA-Z_-]*\)[[:space:]]*=.*/\1/p;}' "$dir/pyproject.toml" 2>/dev/null | head -3)
            if [[ -n "$entry" ]]; then
                while IFS= read -r cmd; do
                    [[ -z "$cmd" ]] && continue
                    commands+=("$py_runner $cmd")
                done <<< "$entry"
            fi
        fi

        commands+=('```')
    fi

    # Rust
    if [[ -f "$dir/Cargo.toml" ]]; then
        commands+=("")
        commands+=("### Rust")
        commands+=("")
        commands+=('```bash')
        commands+=("cargo build                # Build")
        commands+=("cargo test                 # Run tests")
        commands+=("cargo run                  # Run")
        commands+=('```')
    fi

    # Go
    if [[ -f "$dir/go.mod" ]]; then
        commands+=("")
        commands+=("### Go")
        commands+=("")
        commands+=('```bash')
        commands+=("go build ./...             # Build")
        commands+=("go test ./...              # Run tests")
        commands+=("go run .                   # Run")
        commands+=('```')
    fi

    # .NET
    if compgen -G "$dir/*.sln" >/dev/null 2>&1 || compgen -G "$dir/*.csproj" >/dev/null 2>&1; then
        commands+=("")
        commands+=("### .NET")
        commands+=("")
        commands+=('```bash')
        commands+=("dotnet build               # Build")
        commands+=("dotnet test                # Run tests")
        commands+=("dotnet run                 # Run")
        commands+=('```')
    fi

    # Docker
    if [[ -f "$dir/docker-compose.yml" ]] || [[ -f "$dir/docker-compose.yaml" ]] || [[ -f "$dir/compose.yml" ]] || [[ -f "$dir/compose.yaml" ]]; then
        commands+=("")
        commands+=("### Docker")
        commands+=("")
        commands+=('```bash')
        commands+=("docker compose up -d       # Start services")
        commands+=("docker compose down        # Stop services")
        commands+=("docker compose logs -f     # Follow logs")
        commands+=('```')
    fi

    # Frappe / ERPNext
    if [[ -f "$dir/frappe-bench.conf" ]] || [[ -d "$dir/sites" && -f "$dir/sites/common_site_config.json" ]]; then
        commands+=("")
        commands+=("### Frappe Bench")
        commands+=("")
        commands+=('```bash')
        commands+=("bench start                # Start development server")
        commands+=("bench migrate              # Run database migrations")
        commands+=("bench build                # Build assets")
        commands+=("bench clear-cache          # Clear cache")
        commands+=('```')
    fi

    if [[ ${#commands[@]} -eq 0 ]]; then
        echo "<!-- No development commands detected. Fill in manually. -->"
    else
        printf '%s\n' "${commands[@]}"
    fi
}

DEV_COMMANDS=$(detect_dev_commands "$TARGET_DIR")

# --- Generate CLAUDE.md ---

if [[ -f "$TARGET_DIR/CLAUDE.md" ]]; then
    echo "CLAUDE.md already exists — skipping (delete it first to regenerate)"
else
    # Build CLAUDE.md by processing template line by line
    {
        while IFS= read -r line; do
            case "$line" in
                *'{{PROJECT_NAME}}'*)
                    echo "${line//\{\{PROJECT_NAME\}\}/$PROJECT_NAME}"
                    ;;
                *'{{TECH_STACK}}'*)
                    echo "$TECH_STACK"
                    ;;
                *'{{PROJECT_STRUCTURE}}'*)
                    echo "$PROJECT_STRUCTURE"
                    ;;
                *'{{DEV_COMMANDS}}'*)
                    echo "$DEV_COMMANDS"
                    ;;
                *)
                    echo "$line"
                    ;;
            esac
        done < "$TEMPLATE_DIR/CLAUDE.md.template"
    } > "$TARGET_DIR/CLAUDE.md"
    echo "Created CLAUDE.md"
fi

# --- Update .gitignore ---

GITIGNORE_ENTRIES="CLAUDE.local.md
.claude/settings.local.json"

if [[ -f "$TARGET_DIR/.gitignore" ]]; then
    NEEDS_UPDATE=false
    while IFS= read -r entry; do
        if ! grep -qF "$entry" "$TARGET_DIR/.gitignore"; then
            NEEDS_UPDATE=true
            break
        fi
    done <<< "$GITIGNORE_ENTRIES"

    if $NEEDS_UPDATE; then
        printf '\n# Claude Code\n%s\n' "$GITIGNORE_ENTRIES" >> "$TARGET_DIR/.gitignore"
        echo "Updated .gitignore"
    fi
else
    printf '# Claude Code\n%s\n' "$GITIGNORE_ENTRIES" > "$TARGET_DIR/.gitignore"
    echo "Created .gitignore"
fi

# --- Summary ---

echo ""
echo "Done! Project: $PROJECT_NAME"
echo ""

if [[ "$MODE" == "pilot" ]]; then
    echo "Next steps:"
    echo "  cd $TARGET_DIR"
    echo "  ccp                          # Start Claude with Pilot"
    echo "  /setup-rules                 # Auto-generate rules from codebase"
else
    echo "Next steps:"
    echo "  cd $TARGET_DIR"
    echo "  Edit CLAUDE.md and .claude/rules/ to configure behavior"
    echo "  cc                           # Start Claude Code"
fi
