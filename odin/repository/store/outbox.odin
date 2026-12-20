package store

import "../../platform/sqlite"

// Keep the exact operation field order and sorted payload keys used by Go's
// stateBody. Drafts never enter the queue. A missing submitted record becomes
// a tombstone, preserving the canonical identity from the original operation.
ATTENDANCE_ROWS :: `
WITH grant_data AS (
 SELECT json_extract(body,'$.SessionID') session_id,
        json_extract(body,'$.DatasetID') dataset_id FROM sync_config WHERE id=1
), records AS (
 SELECT 'attendance:'||m.remote_id||':'||l.date record_id,
        m.class_id,m.remote_id,l.date,c.curriculum_version,'attendance' kind,
        json_object('status',a.status) payload
 FROM attendance a JOIN lessons l ON l.id=a.lesson_id
 JOIN courses c ON c.id=l.course_id JOIN sync_mapping m ON m.local_id=a.enrollment_id
`
ATTEMPT_ROWS :: ` UNION ALL
 SELECT a.id,m.class_id,m.remote_id,l.date,a.curriculum_version,'attempt',
        json_patch(json_object(
          'createdAt',a.created_at,
          'results',json((SELECT json_group_array(json_object('status',status,'subskillId',subskill_id))
                     FROM (SELECT status,subskill_id FROM results WHERE attempt_id=a.id ORDER BY subskill_id))),
          'skillId',a.skill_id,'submittedAt',a.submitted_at),
          CASE WHEN t.attempt_id IS NULL THEN '{}' ELSE json_object('timed',json_object(
            'elapsedMs',t.elapsed_ms,'lapsCompleted',t.laps_completed,'lapsRequired',t.laps_required)) END)
 FROM attempts a JOIN lessons l ON l.id=a.lesson_id
 JOIN sync_mapping m ON m.local_id=a.enrollment_id
 LEFT JOIN timed_attempts t ON t.attempt_id=a.id WHERE a.submitted_at IS NOT NULL
`
STATE_BODY :: `), current_state AS (
 SELECT record_id,json_object('operationId','','sessionId',session_id,'datasetId',dataset_id,
    'classId',class_id,'enrollmentId',remote_id,'recordId',record_id,
    'kind',kind,'action','upsert','baseRevision',0,'lessonDate',date,
    'curriculumVersion',curriculum_version,'payload',json(payload)) body
 FROM records CROSS JOIN grant_data
), escaped AS (
 SELECT record_id,replace(replace(replace(replace(replace(body,
   '&','\u0026'),'<','\u003c'),'>','\u003e'),char(8232),'\u2028'),char(8233),'\u2029') body
 FROM current_state
)`

CURRENT_STATE :: ATTENDANCE_ROWS + ATTEMPT_ROWS + STATE_BODY

// Go escapes HTML and line separator characters even in JSON string values.
// Accept older Odin databases with plain text as well as Go's escaped form.
WITH_TOMBSTONES :: `, desired AS (
 SELECT record_id,body FROM escaped
 UNION ALL
 SELECT record_id,json_set(body,'$.action','delete','$.payload',json('{}'))
 FROM sync_state WHERE json_extract(body,'$.action')!='delete'
 AND record_id NOT IN (SELECT record_id FROM current_state)
)`
DIFFERENCES :: `
SELECT d.record_id,d.body,coalesce(s.revision,0) revision,
       json_extract(d.body,'$.action') action
FROM desired d LEFT JOIN sync_state s USING(record_id)
WHERE d.body IS NOT replace(replace(replace(replace(replace(json(s.body),
  '&','\u0026'),'<','\u003c'),'>','\u003e'),char(8232),'\u2028'),char(8233),'\u2029')
ORDER BY d.record_id`

CHANGES :: CURRENT_STATE + WITH_TOMBSTONES + DIFFERENCES

// An attendance upsert can only change one mapped record. No other records
// are enumerated here, so missing rows must never produce tombstones.
ATTENDANCE_CHANGE :: ATTENDANCE_ROWS + " WHERE a.lesson_id=? AND a.enrollment_id=?" +
	STATE_BODY + ", desired AS (SELECT record_id,body FROM escaped)" + DIFFERENCES

commit_attendance :: proc(s: ^Store,lesson,person: string) -> string {
	if err := capture(s,ATTENDANCE_CHANGE,lesson,person); err!="" { rollback(s); return err }
	return commit_local(s)
}

capture_sync :: proc(s: ^Store) -> string { return capture(s,CHANGES) }

// After accepting a remote batch use the exact local representation as the
// baseline. Pending edits and tombstones keep their original state.
normalize_clean :: proc(s: ^Store) -> string {
	return exec(s, CURRENT_STATE + `
		UPDATE sync_state AS s SET body=e.body FROM escaped e WHERE e.record_id=s.record_id
		AND NOT EXISTS(SELECT 1 FROM sync_outbox o WHERE o.record_id=s.record_id)`)
}

// Call only inside an open write transaction. Frozen edits may have reached
// the server. Retain the first create before deleting an unseen record.
@(private)
capture :: proc(s: ^Store,sql: string,args: ..sqlite.Value) -> string {
	grant, err := one(s, "SELECT json_extract(body,'$.SessionID') session,json_extract(body,'$.DatasetID') dataset FROM sync_config WHERE id=1")
	if err == NOT_FOUND { return "" }
	if err != "" { return err }
	if str(grant, "session") == "" || str(grant, "dataset") == "" { return "invalid sync identity" }
	changes, e := rows(s, sql, ..args)
	if e != "" { return e }
	for change in changes {
		key, body := str(change, "record_id"), str(change, "body")
		revision := num(change, "revision")
		err = exec(s, `DELETE FROM sync_outbox WHERE record_id=?1 AND frozen=0
			AND (?2!='delete' OR seq<>(SELECT MIN(seq) FROM sync_outbox WHERE record_id=?1))`, key, str(change, "action"))
		if err != "" { return err }
		err = exec(s, `INSERT INTO sync_outbox(operation_id,record_id,body)
			VALUES(?1,?2,json_set(?3,'$.operationId',?1,'$.baseRevision',?4))`, id(), key, body, revision)
		if err != "" { return err }
		err = exec(s, "INSERT INTO sync_state VALUES(?,?,?) ON CONFLICT(record_id) DO UPDATE SET body=excluded.body", key, body, revision)
		if err != "" { return err }
	}
	return ""
}
