#!/usr/bin/env bash
# The "wait && mark UP || mark FAILED" lines are safe because mark only echoes.
# shellcheck disable=SC2015
# Spike measurement: clone a SUT, stand it up, wait for an HTTP 200, record
# wall time and memory, then tear down. Same script on host and in the VM so
# the two runs differ only in where they execute.
# Usage: standup.sh <workdir> <voting|petclinic|fastapi> [port-offset]
set -uo pipefail
work=$1 sut=$2 off=${3:-0}
mkdir -p "$work" && cd "$work" || exit 1
port_free() { ! curl -s -o /dev/null --max-time 2 "http://localhost:$1"; }
for p in 80 5432 8000 $((8080+off)) $((8081+off)); do
  port_free "$p" || { echo "port $p busy before start, refusing to measure"; exit 2; }
done
t0=$(date +%s)
mark() { echo "$(( $(date +%s) - t0 ))s $*"; }
wait_http() {  # url, timeout seconds, text the SUT's page must contain
  # A bare 200 isn't enough. A leftover container on the same port answered
  # for petclinic once. Refuse a port that is busy before we start, and match
  # page content.
  local end=$(( $(date +%s) + $2 ))
  while (( $(date +%s) < end )); do
    curl -s --max-time 3 "$1" | grep -q "$3" && return 0
    sleep 3
  done
  return 1
}
mem() { echo "docker mem: $(docker stats --no-stream --format '{{.MemUsage}}' 2>/dev/null | awk '{v=$1; if(v~/GiB/){sub("GiB","",v);s+=v*1024}else if(v~/MiB/){sub("MiB","",v);s+=v}} END{printf "%d MiB", s}')"; }
case $sut in
  voting)
    git clone -q --depth 1 https://github.com/dockersamples/example-voting-app sut && mark cloned
    cd sut || exit 1
    # Remap published ports so host and VM runs never collide.
    sed -i "s/\"8080:80\"/\"$((8080+off)):80\"/; s/\"8081:80\"/\"$((8081+off)):80\"/" docker-compose.yml
    docker compose up -d --build >build.log 2>&1; mark "compose up rc=$?"
    wait_http "http://localhost:$((8080+off))" 600 "Cats vs Dogs" && mark "vote UP" || { mark "vote FAILED"; tail -20 build.log; }
    wait_http "http://localhost:$((8081+off))" 120 "result" && mark "result UP" || mark "result FAILED"
    mem; docker compose down -v --rmi local >/dev/null 2>&1; mark "down" ;;
  fastapi)
    git clone -q --depth 1 https://github.com/fastapi/full-stack-fastapi-template sut && mark cloned
    cd sut || exit 1
    docker compose up -d --build >build.log 2>&1; mark "compose up rc=$?"
    wait_http "http://localhost:8000/api/v1/utils/health-check/" 900 "true" && mark "backend UP" || { mark "backend FAILED"; tail -30 build.log; docker compose ps; }
    # The current template runs its frontend with bun outside compose
    # (development.md), so a healthy backend is the stand-up signal.
    mem; docker compose down -v --rmi local >/dev/null 2>&1; mark "down" ;;
  petclinic)
    git clone -q --depth 1 https://github.com/spring-projects/spring-petclinic sut && mark cloned
    # devbox lives beside the SUT, never inside it. Inside, the SUT's own
    # checks scan .devbox/ (petclinic's NoHttp check failed the build on JDK
    # man pages).
    devbox init >/dev/null 2>&1 && devbox add jdk21 >devbox.log 2>&1; mark "devbox add rc=$?"
    dx() { devbox run -c "$work" -- bash -c "cd '$work/sut' && $*"; }
    dx java -version 2>&1 | tail -1; mark "devbox shell ready"
    dx ./mvnw -q -B -DskipTests package >sut-build.log 2>&1; mark "package rc=$?"
    [[ -f sut-build.log ]] && grep -m5 ERROR sut-build.log
    port=$((8080+off))
    dx java -jar target/*.jar --server.port=$port >run.log 2>&1 &
    wait_http "http://localhost:$port" 300 "PetClinic" && mark "app UP" || { mark "app FAILED"; tail -20 run.log; }
    pkill -f "server.port=$port"; mark "stopped" ;;
esac
