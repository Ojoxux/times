-- ネイティブ版の runMigration が作る表と同じ（persistent が差分を比べるため）。
CREATE TABLE "user"("id" INTEGER PRIMARY KEY,"github_id" INTEGER NOT NULL,"login" VARCHAR NOT NULL,"name" VARCHAR NULL,"avatar_url" VARCHAR NULL,"created_at" TIMESTAMP NOT NULL,CONSTRAINT "unique_github_id" UNIQUE ("github_id"));
CREATE TABLE "allowed_user"("id" INTEGER PRIMARY KEY,"login" VARCHAR NOT NULL,"github_id" INTEGER NULL,"is_author" BOOLEAN NOT NULL,"note" VARCHAR NULL,"created_at" TIMESTAMP NOT NULL,CONSTRAINT "unique_allowed_login" UNIQUE ("login"));
CREATE TABLE "log_entry"("id" INTEGER PRIMARY KEY,"body" VARCHAR NULL,"reference_id" INTEGER NULL REFERENCES "log_entry" ON DELETE RESTRICT ON UPDATE RESTRICT,"created_at" TIMESTAMP NOT NULL,"deleted" BOOLEAN NOT NULL);
