{-# LANGUAGE FlexibleContexts #-}
{-# LANGUAGE OverloadedStrings #-}

module Service.LogMigration
    ( migratePostsToLogEntries
    , LogMigrationReport (..)
    , LogMigrationError (..)
    ) where

import Control.Exception (Exception, throwIO)
import Control.Monad (forM_, unless, when)
import Control.Monad.IO.Class (liftIO)
import Data.List (sort)
import qualified Data.Map.Strict as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import qualified Data.Text as T
import Database.Persist.Sql

import Model.Schema
import Support.MarkdownToPlainText (markdownToPlainText)

data LogMigrationReport = LogMigrationReport
    { sourcePostCount :: Int
    , legacyEntryCount :: Int
    , insertedEntryCount :: Int
    , deletedEntryCount :: Int
    , referencedEntryCount :: Int
    , firstEntryId :: Maybe LogEntryId
    , lastEntryId :: Maybe LogEntryId
    }
    deriving (Eq, Show)

data LogMigrationError
    = MarkdownConversionFailed PostId Text
    | MissingReference PostId PostId
    | LateLegacyPost PostId
    | InvalidReference PostId LogEntryId LogEntryId
    | ValidationFailed Text
    deriving (Eq)

instance Show LogMigrationError where
    show (MarkdownConversionFailed postId reason) =
        "Markdown conversion failed for legacy Post "
            <> showKey postId
            <> ": "
            <> T.unpack reason
    show (MissingReference postId parentId) =
        "Missing reference while migrating legacy Post "
            <> showKey postId
            <> ": parent Post "
            <> showKey parentId
    show (LateLegacyPost postId) =
        "Late legacy Post would break chronological IDs: " <> showKey postId
    show (InvalidReference postId entryId referenceId) =
        "Invalid reference while migrating legacy Post "
            <> showKey postId
            <> ": LogEntry "
            <> showKey entryId
            <> " -> "
            <> showKey referenceId
    show (ValidationFailed reason) = "Log migration validation failed: " <> T.unpack reason

instance Exception LogMigrationError

migratePostsToLogEntries :: ConnectionPool -> IO LogMigrationReport
migratePostsToLogEntries pool = runSqlPool migratePosts pool

migratePosts :: SqlPersistT IO LogMigrationReport
migratePosts = do
    posts <- selectList [] [Asc PostCreatedAt, Asc PostId]
    initialEntries <- selectList [] [Asc LogEntryId]
    let initialMap = legacyMap initialEntries

    validateExistingOrder posts initialMap
    forM_ posts $ syncPost initialMap

    migratedEntries <- selectList [] [Asc LogEntryId]
    let migratedMap = legacyMap migratedEntries
    forM_ posts $ syncReference migratedMap

    finalEntries <- selectList [] [Asc LogEntryId]
    validateMigration posts finalEntries

    let legacyEntries = filter (isJust . logEntryLegacyPostId . entityVal) finalEntries
        legacyIds = map entityKey legacyEntries
        sourceCount = length posts
    pure
        LogMigrationReport
            { sourcePostCount = sourceCount
            , legacyEntryCount = length legacyEntries
            , insertedEntryCount = sourceCount - Map.size initialMap
            , deletedEntryCount = length $ filter (isJust . postDeletedAt . entityVal) posts
            , referencedEntryCount = length $ filter (isJust . postParentId . entityVal) posts
            , firstEntryId = listHead legacyIds
            , lastEntryId = listLast legacyIds
            }

validateExistingOrder :: [Entity Post] -> Map.Map PostId LogEntryId -> SqlPersistT IO ()
validateExistingOrder posts mapping = do
    findLate Nothing posts
    let existingIds = [entryId | Entity postId _ <- posts, Just entryId <- [Map.lookup postId mapping]]
    unless (strictlyIncreasing existingIds) $
        throwMigration $
            ValidationFailed "existing legacy IDs do not follow Post chronology"
    where
        findLate _ [] = pure ()
        findLate latePost (Entity postId _ : rest) =
            case (latePost, Map.member postId mapping) of
                (Nothing, True) -> findLate Nothing rest
                (Nothing, False) -> findLate (Just postId) rest
                (Just firstLate, True) -> throwMigration $ LateLegacyPost firstLate
                (Just firstLate, False) -> findLate (Just firstLate) rest

syncPost :: Map.Map PostId LogEntryId -> Entity Post -> SqlPersistT IO ()
syncPost mapping (Entity postId post) = do
    body <- migratedBody postId post
    let deleted = isJust $ postDeletedAt post
        values =
            [ LogEntryBody =. body
            , LogEntryCreatedAt =. postCreatedAt post
            , LogEntryDeleted =. deleted
            ]
    case Map.lookup postId mapping of
        Just entryId -> update entryId values
        Nothing ->
            insert_
                LogEntry
                    { logEntryBody = body
                    , logEntryReferenceId = Nothing
                    , logEntryCreatedAt = postCreatedAt post
                    , logEntryDeleted = deleted
                    , logEntryLegacyPostId = Just postId
                    }

migratedBody :: PostId -> Post -> SqlPersistT IO (Maybe Text)
migratedBody postId post
    | isJust (postDeletedAt post) = pure Nothing
    | otherwise =
        case markdownToPlainText $ postBody post of
            Left reason -> throwMigration $ MarkdownConversionFailed postId reason
            Right body -> pure $ Just body

syncReference :: Map.Map PostId LogEntryId -> Entity Post -> SqlPersistT IO ()
syncReference mapping (Entity postId post) = do
    entryId <- lookupEntry postId postId mapping
    referenceId <- traverse (\parentId -> lookupEntry postId parentId mapping) $ postParentId post
    forM_ referenceId $ \targetId ->
        when (targetId >= entryId) $
            throwMigration $
                InvalidReference postId entryId targetId
    update entryId [LogEntryReferenceId =. referenceId]

lookupEntry :: PostId -> PostId -> Map.Map PostId LogEntryId -> SqlPersistT IO LogEntryId
lookupEntry sourcePostId wantedPostId mapping =
    case Map.lookup wantedPostId mapping of
        Nothing -> throwMigration $ MissingReference sourcePostId wantedPostId
        Just entryId -> pure entryId

validateMigration :: [Entity Post] -> [Entity LogEntry] -> SqlPersistT IO ()
validateMigration posts entries = do
    let mapping = legacyMap entries
        legacyEntries = filter (isJust . logEntryLegacyPostId . entityVal) entries
    unless (length posts == length legacyEntries) $
        throwMigration $
            ValidationFailed "source Post count and legacy LogEntry count differ"

    let numericIds = map (fromSqlKey . entityKey) entries
        expectedIds = [1 .. fromIntegral $ length entries]
    unless (numericIds == expectedIds) $
        throwMigration $
            ValidationFailed "LogEntry IDs are not consecutive from 1"

    forM_ posts $ validatePost mapping
    forM_ entries validateEntry

validatePost :: Map.Map PostId LogEntryId -> Entity Post -> SqlPersistT IO ()
validatePost mapping (Entity postId post) = do
    entryId <- lookupEntry postId postId mapping
    maybeEntry <- get entryId
    entry <- maybe (throwMigration $ ValidationFailed "mapped LogEntry is missing") pure maybeEntry
    expectedBody <- migratedBody postId post
    expectedReference <- traverse (\parentId -> lookupEntry postId parentId mapping) $ postParentId post
    unless
        ( logEntryBody entry == expectedBody
            && logEntryCreatedAt entry == postCreatedAt post
            && logEntryDeleted entry == isJust (postDeletedAt post)
            && logEntryReferenceId entry == expectedReference
        )
        $ throwMigration
        $ ValidationFailed
        $ "LogEntry does not match legacy Post " <> T.pack (showKey postId)

validateEntry :: Entity LogEntry -> SqlPersistT IO ()
validateEntry (Entity entryId entry) = do
    when (logEntryDeleted entry && isJust (logEntryBody entry)) $
        throwMigration $
            ValidationFailed "deleted LogEntry retains a body"
    when (not (logEntryDeleted entry) && not (isJust $ logEntryBody entry)) $
        throwMigration $
            ValidationFailed "non-deleted LogEntry has no body"
    forM_ (logEntryReferenceId entry) $ \referenceId -> do
        when (referenceId >= entryId) $
            throwMigration $
                ValidationFailed "LogEntry reference is not earlier than its source"
        target <- get referenceId
        unless (isJust target) $
            throwMigration $
                ValidationFailed "LogEntry reference target is missing"

legacyMap :: [Entity LogEntry] -> Map.Map PostId LogEntryId
legacyMap =
    Map.fromList
        . foldMap
            ( \(Entity entryId entry) ->
                maybe [] (\postId -> [(postId, entryId)]) $ logEntryLegacyPostId entry
            )

strictlyIncreasing :: (Ord a) => [a] -> Bool
strictlyIncreasing values = values == sort values && and (zipWith (<) values $ drop 1 values)

throwMigration :: LogMigrationError -> SqlPersistT IO a
throwMigration = liftIO . throwIO

showKey :: (ToBackendKey SqlBackend record) => Key record -> String
showKey = show . fromSqlKey

listHead :: [a] -> Maybe a
listHead [] = Nothing
listHead (value : _) = Just value

listLast :: [a] -> Maybe a
listLast [] = Nothing
listLast values = Just $ last values
