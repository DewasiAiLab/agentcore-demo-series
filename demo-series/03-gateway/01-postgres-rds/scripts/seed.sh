#!/usr/bin/env bash
# Seed the database over the RDS Data API. Runs each statement in seed.sql,
# retrying while a freshly created Serverless v2 cluster finishes waking up.
set -euo pipefail

: "${CLUSTER_ARN:?}"; : "${SECRET_ARN:?}"; : "${DB_NAME:?}"; : "${AWS_REGION:?}"; : "${SQL_FILE:?}"

exec_sql() {
  aws rds-data execute-statement \
    --region "$AWS_REGION" \
    --resource-arn "$CLUSTER_ARN" \
    --secret-arn "$SECRET_ARN" \
    --database "$DB_NAME" \
    --sql "$1" >/dev/null
}

# Wait for the Data API to be ready (cluster cold start can take a minute or two).
echo "Waiting for the database to accept Data API calls..."
for i in $(seq 1 30); do
  if exec_sql "SELECT 1" 2>/dev/null; then
    echo "Database is ready."
    break
  fi
  if [ "$i" -eq 30 ]; then
    echo "Database did not become ready in time." >&2
    exit 1
  fi
  sleep 10
done

# Split seed.sql into individual statements (statements are ;-terminated and
# contain no embedded semicolons), then run each one.
echo "Seeding schema + data..."
STATEMENTS=$(python3 -c '
import sys
sql = open(sys.argv[1]).read()
for s in [x.strip() for x in sql.split(";") if x.strip()]:
    print(s.replace(chr(10), " "))
' "$SQL_FILE")

while IFS= read -r stmt; do
  [ -z "$stmt" ] && continue
  exec_sql "$stmt"
done <<< "$STATEMENTS"

echo "Seed complete."
