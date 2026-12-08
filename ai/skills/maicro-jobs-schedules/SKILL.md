---
name: maicro-jobs-schedules
description: Inspect, troubleshoot or configure mAIcro asynchronous jobs and CRON schedules. Use for background execution, job status, retries and recurring workflows.
---

# Jobs and schedules

Use the live schema to discover `AsyncJob`, `AsyncJobs`, `QueueJob`, `AwaitJobCompletion`, `CronJobs`, `CronJob`, `CronJobLogs` and the relevant mutation input/output fields. Features and access depend on instance configuration and user permissions. Inspect only the job or schedule needed; job inputs and logs may contain sensitive data.

1. Determine whether the request is a one-off execution, an asynchronous job or a recurring schedule. Inspect the target script/flow and its dependencies before queueing or scheduling it.
2. Check the current job or schedule, state, timestamps, errors and relevant logs. A queued or triggered job is not the same as completed work. Wait or poll within reasonable bounds and report timeouts and terminal failures explicitly.
3. Before creating or changing a schedule, agree on the action, target, frequency, time zone interpretation, permissions, expected side effects and how to stop it. Inspect the current input schema and verify actual scheduler behavior; do not assume defaults or enable recurring work without approval.
4. Avoid blindly retrying operations with side effects. Determine whether the previous execution already made changes and whether rerunning is safe. Prefer scoped actions; do not terminate all jobs, clear logs or delete all schedules to troubleshoot one task.
5. Verify the created or updated definition by reading it back. If a test execution is authorized, check the resulting job/log and final effect, then report whether the schedule remains active.

## Inspect a bounded list

After checking the live schema and authorization, this read-only query provides a starting point:

```graphql
query RecentJobsAndSchedules {
  AsyncJobs(limit: 5) { id status error }
  CronJobs(limit: 5) { id name status schedule }
}
```

Job errors can contain private details. Inspect a particular job and its logs only as needed and avoid presenting sensitive output to others.
