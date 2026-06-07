#!/usr/bin/env bash
# =============================================================================
#  generate.sh — Order Service project generator (entry point)
#
#  Usage:
#    chmod +x generate.sh && ./generate.sh
#
#  What it does:
#    1. Creates the full directory tree under ./order-service/
#    2. Writes every .java source file (shared-kernel, domain, application,
#       adapters, bootstrap) and every .md documentation file.
#    3. Calls three payload scripts in order:
#         gen_part1.sh  — shared-kernel + domain layer
#         gen_part2.sh  — application layer
#         gen_part3.sh  — adapters + bootstrap + tests + docs
#
#  Requirements: bash >= 4, standard coreutils (mkdir, cat, chmod)
# =============================================================================

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET="${ROOT}/order-service"

echo ""
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║         Order Service — Project Generator                    ║"
echo "║  Stack : Spring Boot 3.x · Java 21 · PostgreSQL · Kafka      ║"
echo "║  Arch  : Hexagonal · DDD · CQRS · Clean · Onion              ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""

if [ -d "$TARGET" ]; then
  echo "⚠️  Directory '$TARGET' already exists."
  CONFIRM=y
  [[ "$CONFIRM" =~ ^[Yy]$ ]] || { echo "Aborted."; exit 1; }
  echo ""
fi

# ── Helper: write a file, creating parent dirs automatically ──────────────────
write_file() {
  local path="$1"
  local full="$TARGET/$path"
  mkdir -p "$(dirname "$full")"
  # Content is passed via stdin (here-doc in the payload scripts)
  cat > "$full"
}
export -f write_file
export TARGET

echo "▶  Running Part 1 — Shared Kernel + Domain Layer …"
bash "${ROOT}/gen_part1.sh"

echo "▶  Running Part 2 — Application Layer …"
bash "${ROOT}/gen_part2.sh"

echo "▶  Running Part 3 — Adapters + Bootstrap + Tests + Docs …"
bash "${ROOT}/gen_part3.sh"

# ── Count results ─────────────────────────────────────────────────────────────
JAVA_COUNT=$(find "$TARGET" -name "*.java" | wc -l | tr -d ' ')
MD_COUNT=$(find "$TARGET" -name "*.md"   | wc -l | tr -d ' ')

echo ""
echo "╔══════════════════════════════════════════════════════════════╗"
printf "║  ✅  Done!  %3s .java files   %2s .md files generated        ║\n" \
       "$JAVA_COUNT" "$MD_COUNT"
echo "║                                                              ║"
echo "║  Project root: ./order-service/                              ║"
echo "║                                                              ║"
echo "║  Next steps:                                                 ║"
echo "║    1. Add a root pom.xml (Maven multi-module) or            ║"
echo "║       settings.gradle (Gradle multi-project).                ║"
echo "║    2. Add db/migration/*.sql Flyway scripts.                 ║"
echo "║    3. Configure application.yml (datasource, kafka, otel).   ║"
echo "║    4. Run: docker compose up -d  (postgres + kafka)          ║"
echo "║    5. Run: mvn verify  (builds + ArchUnit + tests)           ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""
