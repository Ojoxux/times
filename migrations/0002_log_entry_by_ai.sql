-- /ask の回答を自分の投稿と区別する。
ALTER TABLE "log_entry" ADD COLUMN "by_ai" BOOLEAN NOT NULL DEFAULT false;
