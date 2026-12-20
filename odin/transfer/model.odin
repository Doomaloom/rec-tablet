package transfer

import "core:encoding/json"

MAX_PACKAGE_BYTES :: 10 * 1024 * 1024

JSON_Integer :: distinct int
Raw_JSON :: distinct string
LessonDates :: distinct []string

SyncIdentity :: struct {
	schema_version: JSON_Integer `json:"schemaVersion"`,
	session_id: string `json:"sessionId"`,
	dataset_id: string `json:"datasetId"`,
	instructor_id: string `json:"instructorId"`,
	courses: []SyncCourse `json:"courses"`,
}

SyncCourse :: struct {
	source_id: string `json:"sourceId"`,
	class_id: string `json:"classId"`,
	swimmers: []SyncSwimmer `json:"swimmers"`,
}

SyncSwimmer :: struct {
	source_id: string `json:"sourceId"`,
	enrollment_id: string `json:"enrollmentId"`,
}

SyncCredentials :: struct {
	schema_version: JSON_Integer `json:"schemaVersion"`,
	session_id: string `json:"sessionId"`,
	dataset_id: string `json:"datasetId"`,
	instructor_id: string `json:"instructorId"`,
	upload_token: string `json:"uploadToken"`,
	read_token: string `json:"readToken"`,
	expires_at: string `json:"expiresAt"`,
	server: string `json:"-"`,
}

ClassPackage :: struct {
	sync: ^SyncIdentity `json:"sync,omitempty"`,
	credentials: ^SyncCredentials `json:"-"`,
	schema_version: int `json:"schemaVersion"`,
	kind: string `json:"kind"`,
	dataset_id: string `json:"datasetId"`,
	instructor: string `json:"instructor"`,
	courses: []ClassInput `json:"courses"`,
}

ClassInput :: struct {
	lesson_plans: ^[]LessonPlan `json:"lessonPlans,omitempty"`,
	source_id: string `json:"sourceId"`,
	name: string `json:"name"`,
	level: string `json:"level"`,
	start_time: string `json:"startTime"`,
	location: string `json:"location"`,
	lesson_dates: LessonDates `json:"lessonDates"`,
	swimmers: []SwimmerInput `json:"swimmers"`,
}

SwimmerInput :: struct {
	source_id: string `json:"sourceId"`,
	name: string `json:"name"`,
	level: ^string `json:"level,omitempty"`,
}

LessonPlan :: struct {
	date: string `json:"date"`,
	curriculum_level: string `json:"curriculumLevel"`,
	rows: []PlannedRow `json:"rows"`,
}

PlannedRow :: struct {
	skill: string `json:"skill"`,
	skill_id: string `json:"skillId,omitempty"`,
	activity: string `json:"activity"`,
	activities: []PlannedActivity `json:"activities,omitempty"`,
	location: string `json:"location"`,
	duration: JSON_Integer `json:"duration"`,
	equipment: []string `json:"equipment,omitempty"`,
	workout: Raw_JSON `json:"workout,omitempty"`,
}

PlannedActivity :: struct {
	kind: string `json:"kind"`,
	text: string `json:"text"`,
}

Snapshot :: struct {
	schema_version: int `json:"schemaVersion"`,
	kind: string `json:"kind"`,
	exported_at: string `json:"exportedAt"`,
	database_version: int `json:"databaseVersion"`,
	tables: map[string][]json.Object `json:"tables"`,
}
