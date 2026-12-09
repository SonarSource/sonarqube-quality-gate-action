#!/usr/bin/env bats

setup() {
  DIR="$( cd "$( dirname "$BATS_TEST_FILENAME" )" >/dev/null 2>&1 && pwd )"
  PATH="$DIR/../src:$PATH"
  export GITHUB_OUTPUT=${BATS_TEST_TMPDIR}/github_output
  unset GITHUB_STEP_SUMMARY
  touch ${GITHUB_OUTPUT}
  touch metadata_tmp
}

teardown() {
  rm -f metadata_tmp
  unset GITHUB_OUTPUT
}

@test "fail when SONAR_TOKEN not provided" {
  run script/check-quality-gate.sh
  [ "$status" -eq 1 ]
  [ "$output" = "Set the SONAR_TOKEN env variable." ]
}

@test "use URL from SONAR_HOST_URL instead of metadata file when it is provided" {
  export SONAR_TOKEN="test"
  export SONAR_HOST_URL="http://sonarqube.org/" # Add a trailing slash, so we validate it correctly removes it.
  echo "serverUrl=http://localhost:9000" >> metadata_tmp
  echo "ceTaskUrl=http://localhost:9000/api/ce/task?id=AXlCe3gsFwOUsY8YKHTn" >> metadata_tmp

  #mock curl
  function curl() {
    url="${@: -1}"
    if [[ $url == "http://localhost:9000/"* ]]; then
      echo '{"error":["Not found"]}'
    elif [[ $url == "http://sonarqube.org/api/qualitygates/project_status?analysisId"* ]]; then
      echo '{"projectStatus":{"status":"OK"}}'
    else
      echo '{"task":{"analysisId":"AXlCe3jz9LkwR9Gs0pBY","status":"SUCCESS"}}'
    fi
  }
  export -f curl

  run script/check-quality-gate.sh metadata_tmp 300
  [ "$status" -eq 0 ]
}

@test "fail when metadata file not exist" {
  rm -f metadata_tmp
  export SONAR_TOKEN="test"
  run script/check-quality-gate.sh
  [ "$status" -eq 1 ]
  [ "$output" = " does not exist." ]
}

@test "fail when empty metadata file" {
  export SONAR_TOKEN="test"
  run script/check-quality-gate.sh metadata_tmp 300
  [ "$status" -eq 1 ]
  [ "$output" = "Invalid report metadata file." ]
}

@test "fail when no polling timeout is provided" {
  export SONAR_TOKEN="test"
  run script/check-quality-gate.sh metadata_tmp
  [ "$status" -eq 1 ]
  [ "$output" = "'' is an invalid value for the polling timeout. Please use a positive, non-zero number." ]
}

@test "fail when polling timeout is not a number" {
  export SONAR_TOKEN="test"
  run script/check-quality-gate.sh metadata_tmp metadata_tmp
  [ "$status" -eq 1 ]
  [ "$output" = "'metadata_tmp' is an invalid value for the polling timeout. Please use a positive, non-zero number." ]
}

@test "fail when polling timeout is zero" {
  export SONAR_TOKEN="test"
  run script/check-quality-gate.sh metadata_tmp 0
  [ "$status" -eq 1 ]
  [ "$output" = "'0' is an invalid value for the polling timeout. Please use a positive, non-zero number." ]
}

@test "fail when polling timeout is negative" {
  export SONAR_TOKEN="test"
  run script/check-quality-gate.sh metadata_tmp -1
  [ "$status" -eq 1 ]
  [ "$output" = "'-1' is an invalid value for the polling timeout. Please use a positive, non-zero number." ]
}

@test "fail when no Quality Gate status" {
  export SONAR_TOKEN="test"
  echo "serverUrl=http://localhost:9000" >> metadata_tmp
  echo "ceTaskUrl=http://localhost:9000/api/ce/task?id=AXlCe3gsFwOUsY8YKHTn" >> metadata_tmp

  #mock curl
  function curl() {
     echo '{"task":{"analysisId":"AXlCe3jz9LkwR9Gs0pBY","status":"SUCCESS"}}'
  }
  export -f curl

  run script/check-quality-gate.sh metadata_tmp 300

  read -r github_out_actual < ${GITHUB_OUTPUT}

  [ "$status" -eq 1 ]
  [[ "${github_out_actual}" = "quality-gate-status=FAILED" ]]
  [[ "$output" = *"Quality Gate not set for the project. Please configure the Quality Gate in SonarQube or remove sonarqube-quality-gate action from the workflow."* ]]
}

@test "fail when Sonar background task failed with an error message" {
  export SONAR_TOKEN="test"
  echo "serverUrl=http://localhost:9000" >> metadata_tmp
  echo "ceTaskUrl=http://localhost:9000/api/ce/task?id=AXlCe3jz9LkwR9Gs0pBY" >> metadata_tmp

  #mock curl
  function curl() {
     echo '{"task":{"status":"FAILED","errorMessage":"Fact of life: analysis cannot be processed"}}'
  }
  export -f curl

  run script/check-quality-gate.sh metadata_tmp 300

  [ "$status" -eq 1 ]
  [[ "$output" = *"The SonarQube background task FAILED."* ]]
  [[ "$output" = *"Fact of life: analysis cannot be processed"* ]]
}

@test "fail when Sonar background task canceled" {
  export SONAR_TOKEN="test"
  echo "serverUrl=http://localhost:9000" >> metadata_tmp
  echo "ceTaskUrl=http://localhost:9000/api/ce/task?id=AXlCe3jz9LkwR9Gs0pBY" >> metadata_tmp

  #mock curl
  function curl() {
     echo '{"task":{"status":"CANCELED","errorMessage":"Analysis was canceled"}}'
  }
  export -f curl

  run script/check-quality-gate.sh metadata_tmp 300

  [ "$status" -eq 1 ]
  [[ "$output" = *"The SonarQube background task was CANCELED."* ]]
  [[ "$output" != *"Analysis was canceled"* ]]
  [[ "$output" != *"No error message provided."* ]]
}

@test "fail when polling timeout is reached" {
  export SONAR_TOKEN="test"
  echo "serverUrl=http://localhost:9000" >> metadata_tmp
  echo "ceTaskUrl=http://localhost:9000/api/ce/task?id=AXlCe3jz9LkwR9Gs0pBY" >> metadata_tmp

  #mock curl
  function curl() {
     echo '{"task":{"analysisId":"AXlCe3jz9LkwR9Gs0pBY","status":"PENDING"}}'
  }
  export -f curl

  run script/check-quality-gate.sh metadata_tmp 5

  [ "$status" -eq 1 ]
  [[ "$output" = *"Polling timeout reached for waiting for finishing of the Sonar scan! Aborting the check for SonarQube's Quality Gate."* ]]
}

@test "fail when Quality Gate status WARN" {
  export SONAR_TOKEN="test"
  echo "serverUrl=http://localhost:9000" >> metadata_tmp
  echo "ceTaskUrl=http://localhost:9000/api/ce/task?id=AXlCe3gsFwOUsY8YKHTn" >> metadata_tmp
  echo "dashboardUrl=http://localhost:9000/dashboard?id=project&branch=master" >> metadata_tmp

  #mock curl
  function curl() {
    url="${@: -1}"
     if [[ $url == *"/api/qualitygates/project_status?analysisId"* ]]; then
       echo '{"projectStatus":{"status":"WARN"}}'
     else
       echo '{"task":{"analysisId":"AXlCe3jz9LkwR9Gs0pBY","status":"SUCCESS"}}'
     fi
  }
  export -f curl

  run script/check-quality-gate.sh metadata_tmp 300

  read -r github_out_actual < ${GITHUB_OUTPUT}

  [ "$status" -eq 1 ]
  [[ "${github_out_actual}" = "quality-gate-status=WARN" ]]
  [[ "$output" = *"Warnings on Quality Gate."* ]]
  [[ "$output" = *"Detailed information can be found at: http://localhost:9000/dashboard?id=project&branch=master"* ]]
}

@test "fail when Quality Gate status ERROR" {
  export SONAR_TOKEN="test"
  export GITHUB_STEP_SUMMARY="$BATS_TEST_TMPDIR/job summary"
  echo "serverUrl=http://localhost:9000" >> metadata_tmp
  echo "ceTaskUrl=http://localhost:9000/api/ce/task?id=AXlCe3gsFwOUsY8YKHTn" >> metadata_tmp
  echo "dashboardUrl=http://localhost:9000/dashboard?id=project&branch=master" >> metadata_tmp

  #mock curl
  function curl() {
    url="${@: -1}"
     if [[ $url == *"/api/qualitygates/project_status?analysisId"* ]]; then
       echo '{"projectStatus":{"status":"ERROR"}}'
     else
       echo '{"task":{"analysisId":"AXlCe3jz9LkwR9Gs0pBY","status":"SUCCESS"}}'
     fi
  }
  export -f curl

  run script/check-quality-gate.sh metadata_tmp 300

  read -r github_out_actual < ${GITHUB_OUTPUT}

  [ "$status" -eq 1 ]
  [[ "${github_out_actual}" = "quality-gate-status=FAILED" ]]
  [[ "$output" = *"Quality Gate has FAILED."* ]]
  [[ "$output" = *"Detailed information can be found at: http://localhost:9000/dashboard?id=project&branch=master"* ]]
  [[ "$output" != *"Failed quality gate conditions"* ]]
  [ ! -e "$GITHUB_STEP_SUMMARY" ]
}

@test "report only failed Quality Gate conditions in the log and job summary" {
  export SONAR_TOKEN="test"
  export GITHUB_STEP_SUMMARY="$BATS_TEST_TMPDIR/job summary"
  printf 'Existing job summary\n\n' > "$GITHUB_STEP_SUMMARY"
  echo "serverUrl=http://localhost:9000" >> metadata_tmp
  echo "ceTaskUrl=http://localhost:9000/api/ce/task?id=task-id" >> metadata_tmp

  function curl() {
    case "${@: -1}" in
      "http://localhost:9000/api/ce/task?id=task-id")
        echo '{"task":{"analysisId":"analysis-id","status":"SUCCESS"}}'
        ;;
      "http://localhost:9000/api/qualitygates/project_status?analysisId=analysis-id")
        cat <<'JSON'
{
  "projectStatus": {
    "status": "ERROR",
    "conditions": [
      {"status":"OK","metricKey":"new_violations","comparator":"GT","actualValue":"1","errorThreshold":"2"},
      {"status":"ERROR","metricKey":"new_coverage","comparator":"LT","actualValue":"65.9","errorThreshold":"80"},
      {"status":"ERROR","metricKey":"new_blocker_violations","comparator":"GT","actualValue":"1","errorThreshold":"0"},
      {"status":"ERROR","metricKey":"open_issues","comparator":"GT","actualValue":"17"}
    ]
  }
}
JSON
        ;;
      *) return 1 ;;
    esac
  }
  export -f curl

  run script/check-quality-gate.sh metadata_tmp 300

  [ "$status" -eq 1 ]
  [ "$(cat "$GITHUB_OUTPUT")" = "quality-gate-status=FAILED" ]
  summary="$(cat "$GITHUB_STEP_SUMMARY")"
  [[ "$summary" = "Existing job summary"* ]]
  for report in "$output" "$summary"; do
    [[ "$report" = *"| new_coverage | 65.9 | < 80 |"* ]]
    [[ "$report" = *"| new_blocker_violations | 1 | > 0 |"* ]]
    [[ "$report" = *"| open_issues | 17 | — |"* ]]
    [[ "$report" != *"new_violations"* ]]
  done
}

@test "pass when Quality Gate status OK" {
  export SONAR_TOKEN="test"
  echo "serverUrl=http://localhost:9000" >> metadata_tmp
  echo "ceTaskUrl=http://localhost:9000/api/ce/task?id=AXlCe3gsFwOUsY8YKHTn" >> metadata_tmp

  #mock curl
  function curl() {
    url="${@: -1}"
     if [[ $url == *"/api/qualitygates/project_status?analysisId"* ]]; then
       echo '{"projectStatus":{"status":"OK"}}'
     else
       echo '{"task":{"analysisId":"AXlCe3jz9LkwR9Gs0pBY","status":"SUCCESS"}}'
     fi
  }
  export -f curl

  run script/check-quality-gate.sh metadata_tmp 300

  read -r github_out_actual < ${GITHUB_OUTPUT}

  [ "$status" -eq 0 ]
  [[ "${github_out_actual}" = "quality-gate-status=PASSED" ]]
  [[ "$output" = *"Quality Gate has PASSED."* ]]
  [[ "$output" != *"Detailed information can be found at:"* ]]
}

@test "pass when Quality Gate status OK and status starts from IN_PROGRESS" {
  export SONAR_TOKEN="test"
  export COUNTER_FILE=${BATS_TEST_TMPDIR}/counter
  echo "serverUrl=http://localhost:9000" >> metadata_tmp
  echo "ceTaskUrl=http://localhost:9000/api/ce/task?id=AXlCe3gsFwOUsY8YKHTn" >> metadata_tmp

  printf "5" > ${COUNTER_FILE}

  #mock curl
  function curl() {
    read -r counter < ${COUNTER_FILE}

    url="${@: -1}"
     if [[ $url == *"/api/qualitygates/project_status?analysisId"* ]]; then
       echo '{"projectStatus":{"status":"OK"}}'
     elif [[ $counter -gt 0 ]]; then
       echo '{"task":{"analysisId":"AXlCe3jz9LkwR9Gs0pBY","status":"IN_PROGRESS"}}'
       printf "%d\n" "$(( --counter ))" > ${COUNTER_FILE}
     else
       echo '{"task":{"analysisId":"AXlCe3jz9LkwR9Gs0pBY","status":"SUCCESS"}}'
     fi
  }
  export -f curl

  #mock sleep
  function sleep() {
    return 0
  }
  export -f sleep

  run script/check-quality-gate.sh metadata_tmp 300

  read -r github_out_actual < ${GITHUB_OUTPUT}

  [ "$status" -eq 0 ]
  [[ "${github_out_actual}" = "quality-gate-status=PASSED" ]]
  # lines[0] is the dots from waiting for status to move to SUCCESS
  [[ "${lines[0]}" = "....." ]]
  [[ "${lines[1]}" = *"Quality Gate has PASSED."* ]]
}

@test "pass spaces in GITHUB_OUTPUT path are handled" {
  export SONAR_TOKEN="test"
  echo "serverUrl=http://localhost:9000" >> metadata_tmp
  echo "ceTaskUrl=http://localhost:9000/api/ce/task?id=AXlCe3gsFwOUsY8YKHTn" >> metadata_tmp

  #mock curl
  function curl() {
    url="${@: -1}"
     if [[ $url == *"/api/qualitygates/project_status?analysisId"* ]]; then
       echo '{"projectStatus":{"status":"OK"}}'
     else
       echo '{"task":{"analysisId":"AXlCe3jz9LkwR9Gs0pBY","status":"SUCCESS"}}'
     fi
  }
  export -f curl

  # GITHUB_OUTPUT is a path with spaces
  github_output_dir="${BATS_TEST_TMPDIR}/some subdir"
  mkdir -p "${github_output_dir}"
  export GITHUB_OUTPUT="${github_output_dir}/github_output"
  touch "${GITHUB_OUTPUT}"

  run script/check-quality-gate.sh metadata_tmp 300

  read -r github_out_actual < "${GITHUB_OUTPUT}"

  [ "$status" -eq 0 ]
  [[ "${github_out_actual}" = "quality-gate-status=PASSED" ]]
  [[ "$output" = *"Quality Gate has PASSED."* ]]
}

@test "pass fall back to set-output if GITHUB_OUTPUT unset" {
  export SONAR_TOKEN="test"
  unset GITHUB_OUTPUT
  echo "serverUrl=http://localhost:9000" >> metadata_tmp
  echo "ceTaskUrl=http://localhost:9000/api/ce/task?id=AXlCe3gsFwOUsY8YKHTn" >> metadata_tmp

  #mock curl
  function curl() {
    url="${@: -1}"
     if [[ $url == *"/api/qualitygates/project_status?analysisId"* ]]; then
       echo '{"projectStatus":{"status":"OK"}}'
     else
       echo '{"task":{"analysisId":"AXlCe3jz9LkwR9Gs0pBY","status":"SUCCESS"}}'
     fi
  }
  export -f curl

  run script/check-quality-gate.sh metadata_tmp 300

  [ "$status" -eq 0 ]
  [[ "$output" = *"::set-output name=quality-gate-status::PASSED"* ]]
  [[ "$output" = *"Quality Gate has PASSED."* ]]
}
