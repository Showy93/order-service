#!/usr/bin/env bash
# =============================================================================
#  generate.sh — Order Service project generator (entry point)
#
#  Usage:
#    chmod +x generate.sh gen_part1.sh gen_part2.sh gen_part3.sh gen_poms.sh
#    ./generate.sh
#
#  What it does:
#    Creates ./order-service/ with 175+ .java files + 5 .md files + 6 pom.xml files.
#
#  Requirements: bash >= 4, standard coreutils (mkdir, cat, chmod)
# =============================================================================

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET="${ROOT}/order-service"

echo ""
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║         Order Service — Project Generator                    ║"
echo "║  Stack : Spring Boot 3.3 · Java 21 · PostgreSQL · Kafka      ║"
echo "║  Arch  : Hexagonal · DDD · CQRS · Clean · Onion              ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""

if [ -d "$TARGET" ]; then
  echo "⚠️  Directory '$TARGET' already exists."
  read -rp "   Overwrite? [y/N]: " CONFIRM
  [[ "$CONFIRM" =~ ^[Yy]$ ]] || { echo "Aborted."; exit 1; }
  echo ""
fi

# ── Helper exported to all sub-scripts ────────────────────────────────────────
write_file() {
  local path="$1"
  local full="$TARGET/$path"
  mkdir -p "$(dirname "$full")"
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

echo "▶  Running Part 4 — Maven POM files …"
bash "${ROOT}/gen_poms.sh"

# ── Count results ─────────────────────────────────────────────────────────────
JAVA_COUNT=$(find "$TARGET" -name "*.java" | wc -l | tr -d ' ')
MD_COUNT=$(  find "$TARGET" -name "*.md"   | wc -l | tr -d ' ')
POM_COUNT=$( find "$TARGET" -name "pom.xml"| wc -l | tr -d ' ')

echo ""
echo "╔══════════════════════════════════════════════════════════════╗"
printf "║  ✅  Done!  %3s .java   %2s .md   %1s pom.xml generated       ║\n" \
       "$JAVA_COUNT" "$MD_COUNT" "$POM_COUNT"
echo "║                                                              ║"
echo "║  Project root: ./order-service/                              ║"
echo "║                                                              ║"
echo "║  Build & test (requires Java 21 + Maven 3.9+):              ║"
echo "║    export JAVA_HOME=/path/to/java-21                         ║"
echo "║    mvn compile                         # compile all modules ║"
echo "║    mvn test -pl order-domain -am       # domain unit tests   ║"
echo "║    mvn test -pl order-bootstrap \\      # ArchUnit tests       ║"
echo "║      -Dtest='*ArchTest'                                      ║"
echo "║    mvn test -pl order-bootstrap \\      # integration tests   ║"
echo "║      -Dtest='*IntegrationTest'         # (needs Docker)       ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""
