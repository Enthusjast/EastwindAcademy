ALTER TABLE papers ADD COLUMN questions_json TEXT CHECK(questions_json IS NULL OR json_valid(questions_json));
UPDATE papers SET questions_json=(
  SELECT json_group_array(json(snapshot.data_json)) FROM (
    SELECT q.data_json FROM json_each(papers.question_ids_json) item
    JOIN questions q ON q.id=item.value ORDER BY item.key
  ) snapshot
);
CREATE INDEX papers_daily_rewards ON papers(user_id,day,rewarded);

ALTER TABLE mistakes ADD COLUMN course_id TEXT REFERENCES courses(id);
ALTER TABLE mistakes ADD COLUMN question_json TEXT CHECK(question_json IS NULL OR json_valid(question_json));
UPDATE mistakes SET course_id=(SELECT course_id FROM questions WHERE id=mistakes.question_id),
  question_json=(SELECT data_json FROM questions WHERE id=mistakes.question_id);
CREATE INDEX mistakes_course_history ON mistakes(user_id,course_id,created_at);
