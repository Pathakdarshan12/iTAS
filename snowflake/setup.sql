-- iTAS: complete Snowflake setup
--
-- How to run: paste into a Snowsight SQL worksheet, then choose "Run All".
-- Needs the ACCOUNTADMIN role. Safe to rerun: it never drops or empties tables.
-- Tables from before salaries had decimals are upgraded; old values stay in *_AMOUNT_INT.
-- The last result lists every object and test; each row should say OK.
--
-- Assembled from job_etl_pipeline.sql and job_extract.sql. If you change those, update this.

USE ROLE ACCOUNTADMIN;

-- ============================================================================
-- 1. Warehouse, database and schema
-- ============================================================================
CREATE WAREHOUSE IF NOT EXISTS COMPUTE_WH
    WAREHOUSE_SIZE = XSMALL
    AUTO_SUSPEND = 60
    AUTO_RESUME = TRUE
    INITIALLY_SUSPENDED = TRUE;
CREATE DATABASE IF NOT EXISTS ITAS;
CREATE SCHEMA IF NOT EXISTS ITAS.DEV;

USE WAREHOUSE COMPUTE_WH;
USE SCHEMA ITAS.DEV;

-- ============================================================================
-- 2. File format, stage and pipeline tables
-- ============================================================================
CREATE FILE FORMAT IF NOT EXISTS my_pipe_format
    TYPE = 'CSV'
    FIELD_DELIMITER = '|'
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
    ESCAPE = '\\'
    SKIP_HEADER = 1;

CREATE STAGE IF NOT EXISTS scrapped_jobs
    FILE_FORMAT = (FORMAT_NAME = 'my_pipe_format')
    COMMENT = 'A named internal stage for loading jobs data.';

CREATE TABLE IF NOT EXISTS JOBS_LOAD (
	ID VARCHAR(1000) NOT NULL,
	SITE VARCHAR(255),
	JOB_URL VARCHAR(1000),
	JOB_URL_DIRECT VARCHAR(1000),
	TITLE VARCHAR(500),
	COMPANY VARCHAR(255),
	LOCATION VARCHAR(255),
	DATE_POSTED VARCHAR(255),
	JOB_TYPE VARCHAR(255),
	SALARY_SOURCE VARCHAR(255),
	INTERVAL VARCHAR(255),
	MIN_AMOUNT VARCHAR(255),
	MAX_AMOUNT VARCHAR(255),
	CURRENCY VARCHAR(255),
	IS_REMOTE VARCHAR(255),
	JOB_LEVEL VARCHAR(255),
	JOB_FUNCTION VARCHAR(500),
	LISTING_TYPE VARCHAR(255),
	EMAILS VARCHAR(500),
	DESCRIPTION VARCHAR(1000000),
	COMPANY_INDUSTRY VARCHAR(255),
	COMPANY_URL VARCHAR(1000),
	COMPANY_LOGO VARCHAR(1000),
	COMPANY_URL_DIRECT VARCHAR(1000),
	COMPANY_ADDRESSES VARCHAR(1000),
	COMPANY_NUM_EMPLOYEES VARCHAR(255),
	COMPANY_REVENUE VARCHAR(255),
	COMPANY_DESCRIPTION VARCHAR(5000),
	SKILLS VARCHAR(2000),
	EXPERIENCE_RANGE VARCHAR(255),
	COMPANY_RATING VARCHAR(255),
	COMPANY_REVIEWS_COUNT VARCHAR(255),
	VACANCY_COUNT VARCHAR(255),
	WORK_FROM_HOME_TYPE VARCHAR(255),
	LOAD_TIMESTAMP TIMESTAMP_NTZ(9),
	BATCH_ID VARCHAR(16777216),
	primary key (ID)
);

CREATE TABLE IF NOT EXISTS JOBS_STAGE (
	STAGE_ID NUMBER(38,0) autoincrement start 1 increment 1 noorder,
	SITE VARCHAR(16777216),
	JOB_URL VARCHAR(16777216),
	JOB_URL_DIRECT VARCHAR(16777216),
	TITLE VARCHAR(16777216),
	COMPANY VARCHAR(16777216),
	LOCATION VARCHAR(16777216),
	DATE_POSTED DATE,
	JOB_TYPE VARCHAR(16777216),
	SALARY_SOURCE VARCHAR(16777216),
	INTERVAL VARCHAR(16777216),
	MIN_AMOUNT NUMBER(38,2),
	MAX_AMOUNT NUMBER(38,2),
	CURRENCY VARCHAR(16777216),
	IS_REMOTE VARCHAR(16777216),
	JOB_LEVEL VARCHAR(16777216),
	JOB_FUNCTION VARCHAR(16777216),
	LISTING_TYPE VARCHAR(16777216),
	EMAILS VARCHAR(16777216),
	DESCRIPTION VARCHAR(16777216),
	COMPANY_INDUSTRY VARCHAR(16777216),
	COMPANY_URL VARCHAR(16777216),
	COMPANY_LOGO VARCHAR(16777216),
	COMPANY_URL_DIRECT VARCHAR(16777216),
	COMPANY_ADDRESSES VARCHAR(16777216),
	COMPANY_NUM_EMPLOYEES NUMBER(38,0),
	COMPANY_REVENUE VARCHAR(16777216),
	COMPANY_DESCRIPTION VARCHAR(16777216),
	SKILLS VARCHAR(16777216),
	EXPERIENCE_RANGE VARCHAR(16777216),
	COMPANY_RATING NUMBER(3,2),
	COMPANY_REVIEWS_COUNT NUMBER(38,0),
	VACANCY_COUNT NUMBER(38,0),
	WORK_FROM_HOME_TYPE VARCHAR(16777216),
	LOAD_TIMESTAMP TIMESTAMP_NTZ(9),
	STAGE_TIMESTAMP TIMESTAMP_NTZ(9),
	BATCH_ID VARCHAR(16777216)
);

CREATE TABLE IF NOT EXISTS JOBS (
    JOB_ID INTEGER AUTOINCREMENT PRIMARY KEY,
    SITE STRING,
    JOB_URL STRING UNIQUE,
    JOB_URL_DIRECT STRING,
    TITLE STRING,
    COMPANY STRING,
    LOCATION STRING,
    DATE_POSTED DATE,
    JOB_TYPE STRING,
    SALARY_SOURCE STRING,
    INTERVAL STRING,
    MIN_AMOUNT NUMBER(38,2),
    MAX_AMOUNT NUMBER(38,2),
    CURRENCY STRING,
    IS_REMOTE STRING,
    JOB_LEVEL STRING,
    JOB_FUNCTION STRING,
    LISTING_TYPE STRING,
    EMAILS STRING,
    DESCRIPTION STRING,
    COMPANY_INDUSTRY STRING,
    COMPANY_URL STRING,
    COMPANY_LOGO STRING,
    COMPANY_URL_DIRECT STRING,
    COMPANY_ADDRESSES STRING,
    COMPANY_NUM_EMPLOYEES NUMBER,
    COMPANY_REVENUE STRING,
    COMPANY_DESCRIPTION STRING,
    SKILLS STRING,
    EXPERIENCE_RANGE STRING,
    COMPANY_RATING NUMBER(3,2),
    COMPANY_REVIEWS_COUNT NUMBER,
    VACANCY_COUNT NUMBER,
    WORK_FROM_HOME_TYPE STRING,
    CREATED_AT TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    UPDATED_AT TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    BATCH_ID STRING
);

CREATE TABLE IF NOT EXISTS BATCH_LOG (
    BATCH_LOG_ID INTEGER AUTOINCREMENT PRIMARY KEY,
    BATCH_ID STRING UNIQUE NOT NULL,
    FILE_NAME STRING,
    FILE_PATH STRING,
    LOAD_START_TIME TIMESTAMP,
    LOAD_END_TIME TIMESTAMP,
    DURATION_SECONDS NUMBER(10,2),
    ROWS_IN_FILE INTEGER,
    ROWS_LOADED_TO_LOAD_TABLE INTEGER,
    ROWS_STAGED_TO_STAGE_TABLE INTEGER,
    ROWS_INSERTED_TO_JOBS_TABLE INTEGER,
    ROWS_UPDATED_IN_JOBS_TABLE INTEGER,
    STATUS STRING,  -- SUCCESS, FAILED, IN_PROGRESS
    ERROR_MESSAGE STRING,
    CREATED_AT TIMESTAMP DEFAULT CURRENT_TIMESTAMP()
);

EXECUTE IMMEDIATE $$
DECLARE
    old_columns CURSOR FOR
        SELECT TABLE_NAME, COLUMN_NAME
        FROM INFORMATION_SCHEMA.COLUMNS
        WHERE TABLE_SCHEMA = CURRENT_SCHEMA()
        AND TABLE_NAME IN ('JOBS', 'JOBS_STAGE')
        AND COLUMN_NAME IN ('MIN_AMOUNT', 'MAX_AMOUNT')
        AND NUMERIC_SCALE = 0;
    tbl STRING;
    col STRING;
    stmt STRING;
    upgraded INTEGER DEFAULT 0;
BEGIN
    FOR r IN old_columns DO
        tbl := r.TABLE_NAME;
        col := r.COLUMN_NAME;
        stmt := 'ALTER TABLE ' || tbl || ' ADD COLUMN IF NOT EXISTS ' || col || '_NEW NUMBER(38,2)';
        EXECUTE IMMEDIATE :stmt;
        stmt := 'UPDATE ' || tbl || ' SET ' || col || '_NEW = ' || col;
        EXECUTE IMMEDIATE :stmt;
        stmt := 'ALTER TABLE ' || tbl || ' RENAME COLUMN ' || col || ' TO ' || col || '_INT';
        EXECUTE IMMEDIATE :stmt;
        stmt := 'ALTER TABLE ' || tbl || ' RENAME COLUMN ' || col || '_NEW TO ' || col;
        EXECUTE IMMEDIATE :stmt;
        upgraded := upgraded + 1;
    END FOR;
    RETURN 'Salary columns upgraded: ' || upgraded;
END;
$$;

-- ============================================================================
-- 3. ETL procedure
-- ============================================================================
CREATE OR REPLACE PROCEDURE sp_etl_jobs_pipeline(file_path STRING)
COPY GRANTS
RETURNS STRING
LANGUAGE SQL
AS
$$
DECLARE
    batch_id STRING;
    load_ts TIMESTAMP;
    end_ts TIMESTAMP;
    file_name STRING;
    rows_in_file INTEGER DEFAULT 0;
    rows_loaded INTEGER DEFAULT 0;
    rows_staged INTEGER DEFAULT 0;
    rows_inserted INTEGER DEFAULT 0;
    rows_updated INTEGER DEFAULT 0;
    error_msg STRING DEFAULT NULL;
    batch_status STRING DEFAULT 'IN_PROGRESS';
BEGIN
    -- Generate batch ID and extract filename
    batch_id := UUID_STRING();
    load_ts := CURRENT_TIMESTAMP();
    file_name := SPLIT_PART(:file_path, '/', -1);

    -- Insert initial batch log entry
    INSERT INTO BATCH_LOG (
        BATCH_ID, FILE_NAME, FILE_PATH, LOAD_START_TIME, STATUS
    ) VALUES (
        :batch_id, :file_name, :file_path, :load_ts, 'IN_PROGRESS'
    );

    BEGIN
        -- Step 1: Create temporary table for initial load
        CREATE TEMPORARY TABLE IF NOT EXISTS temp_jobs_load LIKE jobs_load;
        EXECUTE IMMEDIATE 'TRUNCATE TABLE temp_jobs_load';

        -- Step 2: Copy from stage to temp table
        EXECUTE IMMEDIATE '
            COPY INTO temp_jobs_load (
                ID, SITE, JOB_URL, JOB_URL_DIRECT, TITLE, COMPANY, LOCATION, DATE_POSTED,
                JOB_TYPE, SALARY_SOURCE, INTERVAL, MIN_AMOUNT, MAX_AMOUNT, CURRENCY,
                IS_REMOTE, JOB_LEVEL, JOB_FUNCTION, LISTING_TYPE, EMAILS, DESCRIPTION,
                COMPANY_INDUSTRY, COMPANY_URL, COMPANY_LOGO, COMPANY_URL_DIRECT,
                COMPANY_ADDRESSES, COMPANY_NUM_EMPLOYEES, COMPANY_REVENUE,
                COMPANY_DESCRIPTION, SKILLS, EXPERIENCE_RANGE, COMPANY_RATING,
                COMPANY_REVIEWS_COUNT, VACANCY_COUNT, WORK_FROM_HOME_TYPE
            )
            FROM (
                SELECT
                    $1::string, $2::string, $3::string, $4::string, $5::string,
                    $6::string, $7::string, $8::string, $9::string, $10::string,
                    $11::string, $12::string, $13::string, $14::string, $15::string,
                    $16::string, $17::string, $18::string, $19::string, $20::string,
                    $21::string, $22::string, $23::string, $24::string, $25::string,
                    $26::string, $27::string, $28::string, $29::string, $30::string,
                    $31::string, $32::string, $33::string, $34::string
                FROM ' || :file_path || '
            )
            FILE_FORMAT = (FORMAT_NAME = my_pipe_format)';

        -- Get row count from temp table
        SELECT COUNT(*) INTO :rows_in_file FROM temp_jobs_load;

        -- Steps 3-6 succeed or fail together. No DDL may run inside this
        -- transaction: DDL commits implicitly in Snowflake.
        BEGIN TRANSACTION;

        -- Step 3: Insert into jobs_load with batch_id
        INSERT INTO jobs_load (
            ID, SITE, JOB_URL, JOB_URL_DIRECT, TITLE, COMPANY, LOCATION, DATE_POSTED,
            JOB_TYPE, SALARY_SOURCE, INTERVAL, MIN_AMOUNT, MAX_AMOUNT, CURRENCY,
            IS_REMOTE, JOB_LEVEL, JOB_FUNCTION, LISTING_TYPE, EMAILS, DESCRIPTION,
            COMPANY_INDUSTRY, COMPANY_URL, COMPANY_LOGO, COMPANY_URL_DIRECT,
            COMPANY_ADDRESSES, COMPANY_NUM_EMPLOYEES, COMPANY_REVENUE,
            COMPANY_DESCRIPTION, SKILLS, EXPERIENCE_RANGE, COMPANY_RATING,
            COMPANY_REVIEWS_COUNT, VACANCY_COUNT, WORK_FROM_HOME_TYPE,
            load_timestamp, BATCH_ID
        )
        SELECT
            t.ID, t.SITE, t.JOB_URL, t.JOB_URL_DIRECT, t.TITLE, t.COMPANY, t.LOCATION,
            t.DATE_POSTED, t.JOB_TYPE, t.SALARY_SOURCE, t.INTERVAL, t.MIN_AMOUNT,
            t.MAX_AMOUNT, t.CURRENCY, t.IS_REMOTE, t.JOB_LEVEL, t.JOB_FUNCTION,
            t.LISTING_TYPE, t.EMAILS, t.DESCRIPTION, t.COMPANY_INDUSTRY, t.COMPANY_URL,
            t.COMPANY_LOGO, t.COMPANY_URL_DIRECT, t.COMPANY_ADDRESSES,
            t.COMPANY_NUM_EMPLOYEES, t.COMPANY_REVENUE, t.COMPANY_DESCRIPTION, t.SKILLS,
            t.EXPERIENCE_RANGE, t.COMPANY_RATING, t.COMPANY_REVIEWS_COUNT,
            t.VACANCY_COUNT, t.WORK_FROM_HOME_TYPE,
            :load_ts,
            :batch_id
        FROM temp_jobs_load t;

        rows_loaded := SQLROWCOUNT;

        -- Step 4: Insert into jobs_stage (transform, one row per URL in this batch).
        -- URLs from earlier batches are kept so step 5 can update them.
        INSERT INTO jobs_stage (
            SITE, JOB_URL, JOB_URL_DIRECT, TITLE, COMPANY, LOCATION, DATE_POSTED,
            JOB_TYPE, SALARY_SOURCE, INTERVAL, MIN_AMOUNT, MAX_AMOUNT, CURRENCY,
            IS_REMOTE, JOB_LEVEL, JOB_FUNCTION, LISTING_TYPE, EMAILS, DESCRIPTION,
            COMPANY_INDUSTRY, COMPANY_URL, COMPANY_LOGO, COMPANY_URL_DIRECT,
            COMPANY_ADDRESSES, COMPANY_NUM_EMPLOYEES, COMPANY_REVENUE,
            COMPANY_DESCRIPTION, SKILLS, EXPERIENCE_RANGE, COMPANY_RATING,
            COMPANY_REVIEWS_COUNT, VACANCY_COUNT, WORK_FROM_HOME_TYPE,
            LOAD_TIMESTAMP, STAGE_TIMESTAMP, BATCH_ID
        )
        SELECT
            NULLIF(TRIM(l.SITE), ''),
            NULLIF(TRIM(l.JOB_URL), ''),
            NULLIF(TRIM(l.JOB_URL_DIRECT), ''),
            NULLIF(TRIM(l.TITLE), ''),
            NULLIF(TRIM(l.COMPANY), ''),
            NULLIF(TRIM(l.LOCATION), ''),
            TRY_TO_DATE(l.DATE_POSTED, 'YYYY-MM-DD'),
            NULLIF(TRIM(l.JOB_TYPE), ''),
            NULLIF(TRIM(l.SALARY_SOURCE), ''),
            NULLIF(TRIM(l.INTERVAL), ''),
            TRY_TO_NUMBER(l.MIN_AMOUNT, 38, 2),
            TRY_TO_NUMBER(l.MAX_AMOUNT, 38, 2),
            NULLIF(TRIM(l.CURRENCY), ''),
            NULLIF(l.IS_REMOTE, ''),
            NULLIF(TRIM(l.JOB_LEVEL), ''),
            NULLIF(TRIM(l.JOB_FUNCTION), ''),
            NULLIF(TRIM(l.LISTING_TYPE), ''),
            NULLIF(TRIM(l.EMAILS), ''),
            NULLIF(REPLACE(TRIM(l.DESCRIPTION), '*', ''), ''),
            NULLIF(TRIM(l.COMPANY_INDUSTRY), ''),
            NULLIF(TRIM(l.COMPANY_URL), ''),
            NULLIF(l.COMPANY_LOGO, ''),
            NULLIF(TRIM(l.COMPANY_URL_DIRECT), ''),
            NULLIF(TRIM(l.COMPANY_ADDRESSES), ''),
            TRY_TO_NUMBER(REPLACE(REPLACE(SPLIT_PART(l.COMPANY_NUM_EMPLOYEES, ' to ', 1), ',', ''), '+', '')),
            NULLIF(TRIM(l.COMPANY_REVENUE), ''),
            NULLIF(TRIM(l.COMPANY_DESCRIPTION), ''),
            NULLIF(l.SKILLS, ''),
            NULLIF(l.EXPERIENCE_RANGE, ''),
            TRY_TO_NUMBER(l.COMPANY_RATING, 3, 2),
            TRY_TO_NUMBER(l.COMPANY_REVIEWS_COUNT),
            TRY_TO_NUMBER(l.VACANCY_COUNT),
            NULLIF(l.WORK_FROM_HOME_TYPE, ''),
            l.LOAD_TIMESTAMP,
            CURRENT_TIMESTAMP(),
            l.BATCH_ID
        FROM jobs_load l
        WHERE l.BATCH_ID = :batch_id
        QUALIFY ROW_NUMBER() OVER (
            PARTITION BY COALESCE(NULLIF(TRIM(l.JOB_URL), ''), l.ID)
            ORDER BY l.ID
        ) = 1;

        rows_staged := SQLROWCOUNT;

        -- Step 5: Update existing jobs that changed. COALESCE keeps the stored value
        -- when a re-scrape returns nothing for a column.
        MERGE INTO JOBS j
        USING (
            SELECT * FROM jobs_stage WHERE BATCH_ID = :batch_id
        ) s
        ON j.JOB_URL = s.JOB_URL
        WHEN MATCHED AND (
            COALESCE(s.TITLE, j.TITLE) IS DISTINCT FROM j.TITLE
            OR COALESCE(s.COMPANY, j.COMPANY) IS DISTINCT FROM j.COMPANY
            OR COALESCE(s.LOCATION, j.LOCATION) IS DISTINCT FROM j.LOCATION
            OR COALESCE(s.DATE_POSTED, j.DATE_POSTED) IS DISTINCT FROM j.DATE_POSTED
            OR COALESCE(s.JOB_TYPE, j.JOB_TYPE) IS DISTINCT FROM j.JOB_TYPE
            OR COALESCE(s.SALARY_SOURCE, j.SALARY_SOURCE) IS DISTINCT FROM j.SALARY_SOURCE
            OR COALESCE(s.INTERVAL, j.INTERVAL) IS DISTINCT FROM j.INTERVAL
            OR COALESCE(s.MIN_AMOUNT, j.MIN_AMOUNT) IS DISTINCT FROM j.MIN_AMOUNT
            OR COALESCE(s.MAX_AMOUNT, j.MAX_AMOUNT) IS DISTINCT FROM j.MAX_AMOUNT
            OR COALESCE(s.CURRENCY, j.CURRENCY) IS DISTINCT FROM j.CURRENCY
            OR COALESCE(s.IS_REMOTE, j.IS_REMOTE) IS DISTINCT FROM j.IS_REMOTE
            OR COALESCE(s.JOB_LEVEL, j.JOB_LEVEL) IS DISTINCT FROM j.JOB_LEVEL
            OR COALESCE(s.JOB_FUNCTION, j.JOB_FUNCTION) IS DISTINCT FROM j.JOB_FUNCTION
            OR COALESCE(s.DESCRIPTION, j.DESCRIPTION) IS DISTINCT FROM j.DESCRIPTION
            OR COALESCE(s.COMPANY_RATING, j.COMPANY_RATING) IS DISTINCT FROM j.COMPANY_RATING
            OR COALESCE(s.VACANCY_COUNT, j.VACANCY_COUNT) IS DISTINCT FROM j.VACANCY_COUNT
        ) THEN UPDATE SET
            j.TITLE = COALESCE(s.TITLE, j.TITLE),
            j.COMPANY = COALESCE(s.COMPANY, j.COMPANY),
            j.LOCATION = COALESCE(s.LOCATION, j.LOCATION),
            j.DATE_POSTED = COALESCE(s.DATE_POSTED, j.DATE_POSTED),
            j.JOB_TYPE = COALESCE(s.JOB_TYPE, j.JOB_TYPE),
            j.SALARY_SOURCE = COALESCE(s.SALARY_SOURCE, j.SALARY_SOURCE),
            j.INTERVAL = COALESCE(s.INTERVAL, j.INTERVAL),
            j.MIN_AMOUNT = COALESCE(s.MIN_AMOUNT, j.MIN_AMOUNT),
            j.MAX_AMOUNT = COALESCE(s.MAX_AMOUNT, j.MAX_AMOUNT),
            j.CURRENCY = COALESCE(s.CURRENCY, j.CURRENCY),
            j.IS_REMOTE = COALESCE(s.IS_REMOTE, j.IS_REMOTE),
            j.JOB_LEVEL = COALESCE(s.JOB_LEVEL, j.JOB_LEVEL),
            j.JOB_FUNCTION = COALESCE(s.JOB_FUNCTION, j.JOB_FUNCTION),
            j.DESCRIPTION = COALESCE(s.DESCRIPTION, j.DESCRIPTION),
            j.COMPANY_RATING = COALESCE(s.COMPANY_RATING, j.COMPANY_RATING),
            j.VACANCY_COUNT = COALESCE(s.VACANCY_COUNT, j.VACANCY_COUNT),
            j.UPDATED_AT = CURRENT_TIMESTAMP(),
            j.BATCH_ID = s.BATCH_ID;

        rows_updated := SQLROWCOUNT;

        -- Step 6: Insert new jobs into JOBS table
        INSERT INTO JOBS (
            SITE, JOB_URL, JOB_URL_DIRECT, TITLE, COMPANY, LOCATION, DATE_POSTED,
            JOB_TYPE, SALARY_SOURCE, INTERVAL, MIN_AMOUNT, MAX_AMOUNT, CURRENCY,
            IS_REMOTE, JOB_LEVEL, JOB_FUNCTION, LISTING_TYPE, EMAILS, DESCRIPTION,
            COMPANY_INDUSTRY, COMPANY_URL, COMPANY_LOGO, COMPANY_URL_DIRECT,
            COMPANY_ADDRESSES, COMPANY_NUM_EMPLOYEES, COMPANY_REVENUE,
            COMPANY_DESCRIPTION, SKILLS, EXPERIENCE_RANGE, COMPANY_RATING,
            COMPANY_REVIEWS_COUNT, VACANCY_COUNT, WORK_FROM_HOME_TYPE,
            CREATED_AT, UPDATED_AT, BATCH_ID
        )
        SELECT
            s.SITE, s.JOB_URL, s.JOB_URL_DIRECT, s.TITLE, s.COMPANY, s.LOCATION,
            s.DATE_POSTED, s.JOB_TYPE, s.SALARY_SOURCE, s.INTERVAL, s.MIN_AMOUNT,
            s.MAX_AMOUNT, s.CURRENCY, s.IS_REMOTE, s.JOB_LEVEL, s.JOB_FUNCTION,
            s.LISTING_TYPE, s.EMAILS, s.DESCRIPTION, s.COMPANY_INDUSTRY, s.COMPANY_URL,
            s.COMPANY_LOGO, s.COMPANY_URL_DIRECT, s.COMPANY_ADDRESSES,
            s.COMPANY_NUM_EMPLOYEES, s.COMPANY_REVENUE, s.COMPANY_DESCRIPTION, s.SKILLS,
            s.EXPERIENCE_RANGE, s.COMPANY_RATING, s.COMPANY_REVIEWS_COUNT,
            s.VACANCY_COUNT, s.WORK_FROM_HOME_TYPE,
            s.STAGE_TIMESTAMP, s.STAGE_TIMESTAMP, s.BATCH_ID
        FROM jobs_stage s
        LEFT JOIN JOBS j ON s.JOB_URL = j.JOB_URL
        WHERE j.JOB_URL IS NULL
        AND s.BATCH_ID = :batch_id;

        rows_inserted := SQLROWCOUNT;

        COMMIT;

        -- Clean up temp table
        DROP TABLE IF EXISTS temp_jobs_load;

        -- Set success status
        batch_status := 'SUCCESS';
        end_ts := CURRENT_TIMESTAMP();

    EXCEPTION
        WHEN OTHER THEN
            error_msg := SQLERRM;
            ROLLBACK;
            -- Nothing was kept, so do not log partial counts
            rows_loaded := 0;
            rows_staged := 0;
            rows_inserted := 0;
            rows_updated := 0;
            batch_status := 'FAILED';
            end_ts := CURRENT_TIMESTAMP();
            DROP TABLE IF EXISTS temp_jobs_load;
    END;

    -- Update batch log with final results
    UPDATE BATCH_LOG
    SET
        LOAD_END_TIME = :end_ts,
        DURATION_SECONDS = DATEDIFF(SECOND, LOAD_START_TIME, :end_ts),
        ROWS_IN_FILE = :rows_in_file,
        ROWS_LOADED_TO_LOAD_TABLE = :rows_loaded,
        ROWS_STAGED_TO_STAGE_TABLE = :rows_staged,
        ROWS_INSERTED_TO_JOBS_TABLE = :rows_inserted,
        ROWS_UPDATED_IN_JOBS_TABLE = :rows_updated,
        STATUS = :batch_status,
        ERROR_MESSAGE = :error_msg
    WHERE BATCH_ID = :batch_id;

    -- Return summary
    IF (batch_status = 'SUCCESS') THEN
        RETURN 'SUCCESS - Batch ID: ' || :batch_id ||
               ' | File: ' || :file_name ||
               ' | Rows in File: ' || :rows_in_file ||
               ' | Loaded: ' || :rows_loaded ||
               ' | Staged: ' || :rows_staged ||
               ' | Inserted: ' || :rows_inserted ||
               ' | Updated: ' || :rows_updated ||
               ' | Duration: ' || DATEDIFF(SECOND, :load_ts, :end_ts) || 's';
    ELSE
        RETURN 'FAILED - Batch ID: ' || :batch_id || ' | Error: ' || :error_msg;
    END IF;

END;
$$;

-- ============================================================================
-- 4. Skills, extraction tables, views, functions and procedure
-- ============================================================================
CREATE TABLE IF NOT EXISTS SKILLS_MASTER (
    SKILL_ID INTEGER AUTOINCREMENT PRIMARY KEY,
    SKILL_NAME STRING UNIQUE,
    SKILL_CATEGORY STRING,  -- Technical, Soft Skills, Tools, Languages, Frameworks, etc.
    ALIASES STRING,  -- Alternative names (e.g., "JS" for "JavaScript")
    CREATED_AT TIMESTAMP DEFAULT CURRENT_TIMESTAMP()
);

MERGE INTO SKILLS_MASTER m
USING (
SELECT column1 AS SKILL_NAME, column2 AS SKILL_CATEGORY, column3 AS ALIASES FROM VALUES
-- Programming Languages
('Python', 'Programming Language', 'python,py'),
('Java', 'Programming Language', 'java'),
('JavaScript', 'Programming Language', 'javascript,js,ecmascript'),
('TypeScript', 'Programming Language', 'typescript,ts'),
('C++', 'Programming Language', 'c++,cpp'),
('C#', 'Programming Language', 'c#,csharp'),
('Go', 'Programming Language', 'golang,go'),
('Ruby', 'Programming Language', 'ruby'),
('PHP', 'Programming Language', 'php'),
('Swift', 'Programming Language', 'swift'),
('Kotlin', 'Programming Language', 'kotlin'),
('Rust', 'Programming Language', 'rust'),
('SQL', 'Programming Language', 'sql,structured query language'),
('R', 'Programming Language', 'r language'),

-- Frameworks & Libraries
('React', 'Framework', 'react,reactjs,react.js'),
('Angular', 'Framework', 'angular,angularjs'),
('Vue.js', 'Framework', 'vue,vuejs,vue.js'),
('Node.js', 'Framework', 'node,nodejs,node.js'),
('Django', 'Framework', 'django'),
('Flask', 'Framework', 'flask'),
('Spring Boot', 'Framework', 'spring,springboot'),
('.NET', 'Framework', 'dotnet,.net,asp.net,vb.net,ado.net'),
('Express.js', 'Framework', 'express,expressjs'),
('FastAPI', 'Framework', 'fastapi'),
('TensorFlow', 'Framework', 'tensorflow,tf'),
('PyTorch', 'Framework', 'pytorch'),
('Pandas', 'Library', 'pandas'),
('NumPy', 'Library', 'numpy'),

-- Databases
('MySQL', 'Database', 'mysql'),
('PostgreSQL', 'Database', 'postgresql,postgres,psql'),
('MongoDB', 'Database', 'mongodb,mongo'),
('Redis', 'Database', 'redis'),
('Oracle', 'Database', 'oracle db,oracle database'),
('Microsoft SQL Server', 'Database', 'sql server,mssql,ms sql'),
('Cassandra', 'Database', 'cassandra'),
('DynamoDB', 'Database', 'dynamodb'),
('Elasticsearch', 'Database', 'elasticsearch,elastic'),
('Snowflake', 'Database', 'snowflake'),

-- Cloud Platforms
('AWS', 'Cloud Platform', 'aws,amazon web services'),
('Azure', 'Cloud Platform', 'azure,microsoft azure'),
('Google Cloud', 'Cloud Platform', 'gcp,google cloud platform'),
('Docker', 'DevOps Tool', 'docker,containers'),
('Kubernetes', 'DevOps Tool', 'kubernetes,k8s'),
('Jenkins', 'DevOps Tool', 'jenkins'),
('Terraform', 'DevOps Tool', 'terraform'),

-- Data & Analytics
('Tableau', 'Analytics Tool', 'tableau'),
('Power BI', 'Analytics Tool', 'powerbi,power bi'),
('Apache Spark', 'Big Data', 'spark,pyspark'),
('Hadoop', 'Big Data', 'hadoop'),
('Airflow', 'Data Engineering', 'airflow,apache airflow'),
('Kafka', 'Data Engineering', 'kafka,apache kafka'),
('ETL', 'Data Engineering', 'etl,extract transform load'),

-- Soft Skills
('Communication', 'Soft Skill', 'communication'),
('Leadership', 'Soft Skill', 'leadership,team lead'),
('Problem Solving', 'Soft Skill', 'problem solving,problem-solving'),
('Teamwork', 'Soft Skill', 'teamwork,collaboration,team player'),
('Agile', 'Methodology', 'agile,scrum,kanban'),
('Project Management', 'Soft Skill', 'project management,pmp')
) s
ON m.SKILL_NAME = s.SKILL_NAME
WHEN MATCHED THEN UPDATE SET m.SKILL_CATEGORY = s.SKILL_CATEGORY, m.ALIASES = s.ALIASES
WHEN NOT MATCHED THEN INSERT (SKILL_NAME, SKILL_CATEGORY, ALIASES)
    VALUES (s.SKILL_NAME, s.SKILL_CATEGORY, s.ALIASES);

CREATE TABLE IF NOT EXISTS JOB_EXTRACTED_SKILLS (
    EXTRACTION_ID INTEGER AUTOINCREMENT PRIMARY KEY,
    JOB_ID INTEGER,
    SKILL_ID INTEGER,
    SKILL_NAME STRING,
    MENTION_COUNT INTEGER,  -- How many times skill appears
    CONFIDENCE_SCORE NUMBER(3,2),  -- 0-1 score
    EXTRACTED_AT TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    FOREIGN KEY (JOB_ID) REFERENCES JOBS(JOB_ID),
    FOREIGN KEY (SKILL_ID) REFERENCES SKILLS_MASTER(SKILL_ID),
    UNIQUE (JOB_ID, SKILL_ID)
);

CREATE TABLE IF NOT EXISTS JOB_EXTRACTED_REQUIREMENTS (
    REQUIREMENT_ID INTEGER AUTOINCREMENT PRIMARY KEY,
    JOB_ID INTEGER,
    REQUIREMENT_TYPE STRING,  -- Education, Experience, Certification, Language
    REQUIREMENT_VALUE STRING,
    EXTRACTED_AT TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    FOREIGN KEY (JOB_ID) REFERENCES JOBS(JOB_ID)
);

CREATE TABLE IF NOT EXISTS JOB_EXTRACTED_BENEFITS (
    BENEFIT_ID INTEGER AUTOINCREMENT PRIMARY KEY,
    JOB_ID INTEGER,
    BENEFIT_TYPE STRING,  -- Health Insurance, 401k, Remote, Flexible Hours, etc.
    BENEFIT_DESCRIPTION STRING,
    EXTRACTED_AT TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    FOREIGN KEY (JOB_ID) REFERENCES JOBS(JOB_ID)
);

CREATE OR REPLACE VIEW vw_job_skills_summary AS
SELECT
    j.JOB_ID,
    j.TITLE,
    j.COMPANY,
    j.LOCATION,
    j.MIN_AMOUNT,
    j.MAX_AMOUNT,
    COUNT(DISTINCT jes.SKILL_ID) as total_skills,
    LISTAGG(DISTINCT jes.SKILL_NAME, ', ') WITHIN GROUP (ORDER BY jes.SKILL_NAME) as skills_list,
    LISTAGG(DISTINCT jer.REQUIREMENT_VALUE, ', ') WITHIN GROUP (ORDER BY jer.REQUIREMENT_VALUE) as requirements_list,
    LISTAGG(DISTINCT jeb.BENEFIT_TYPE, ', ') WITHIN GROUP (ORDER BY jeb.BENEFIT_TYPE) as benefits_list
FROM JOBS j
LEFT JOIN JOB_EXTRACTED_SKILLS jes ON j.JOB_ID = jes.JOB_ID
LEFT JOIN JOB_EXTRACTED_REQUIREMENTS jer ON j.JOB_ID = jer.JOB_ID
LEFT JOIN JOB_EXTRACTED_BENEFITS jeb ON j.JOB_ID = jeb.JOB_ID
GROUP BY j.JOB_ID, j.TITLE, j.COMPANY, j.LOCATION, j.MIN_AMOUNT, j.MAX_AMOUNT;

CREATE OR REPLACE VIEW vw_top_skills_by_salary AS
SELECT
    jes.SKILL_NAME,
    sm.SKILL_CATEGORY,
    COUNT(DISTINCT j.JOB_ID) as job_count,
    AVG((j.MIN_AMOUNT + j.MAX_AMOUNT) / 2) as avg_salary,
    MIN(j.MIN_AMOUNT) as min_salary,
    MAX(j.MAX_AMOUNT) as max_salary
FROM JOB_EXTRACTED_SKILLS jes
JOIN SKILLS_MASTER sm ON jes.SKILL_ID = sm.SKILL_ID
JOIN JOBS j ON jes.JOB_ID = j.JOB_ID
WHERE j.MIN_AMOUNT IS NOT NULL
GROUP BY jes.SKILL_NAME, sm.SKILL_CATEGORY
ORDER BY avg_salary DESC;

CREATE OR REPLACE FUNCTION count_skill_mentions(description STRING, skill_name STRING, aliases STRING)
RETURNS INTEGER
LANGUAGE PYTHON
RUNTIME_VERSION = '3.12'
HANDLER = 'count_mentions'
AS
$$
import re
from functools import lru_cache

# Single letters and everyday words: only count in this case, alone in a list
LIST_ONLY = {'c': 'C', 'r': 'R', 'go': 'Go|GO'}
# Everyday words that must at least be capitalised ("Spring", not "spring")
CAPITALISED = {'spring', 'express', 'swift', 'rust', 'ruby', 'node', 'elastic'}

LIST_START = r"(?:^|[,;:|/*•·(\[]|\s&\s|(?:^|\s)[-–]\s|\band\b|\bor\b)"
LIST_END = r"(?:$|[,;|/*•·)\]]|\.(?:\s|$)|\s&\s|\s(?:and|or|programming|language|developer)\b)"

@lru_cache(maxsize=None)
def skill_pattern(skill_name, aliases):
    parts = []
    for term in {t.strip().lower() for t in [skill_name] + (aliases or '').split(',')}:
        if not term:
            continue
        if term in LIST_ONLY:
            parts.append(rf"{LIST_START}[ \t]{{0,5}}(?:{LIST_ONLY[term]})(?={LIST_END})")
        elif term in CAPITALISED:
            parts.append(rf"(?<!\w)(?:{term.title()}|{term.upper()})(?![\w+#])")
        elif len(term) <= 2 and term.isalpha():
            # Short aliases such as "js" must not match inside "vue.js"
            parts.append(rf"(?i:(?<![\w.]){term}(?![\w+#]))")
        else:
            # \b fails beside symbols ("C++", ".NET"), so test the neighbours instead
            parts.append(rf"(?i:(?<!\w){re.escape(term)}(?![\w+#]))")
    # Longest first, so "vue.js" is one mention rather than "vue" plus leftovers
    parts.sort(key=len, reverse=True)
    return re.compile('|'.join(parts), re.MULTILINE)

def count_mentions(description, skill_name, aliases):
    if not description or not skill_name:
        return 0
    # Scraped markdown escapes punctuation ("C\+\+")
    text = description.replace(chr(92) * 2, '/').replace(chr(92) + '_', ' ').replace(chr(92), '')
    return sum(1 for _ in skill_pattern(skill_name, aliases).finditer(text))
$$;

CREATE OR REPLACE FUNCTION extract_requirements_from_description(description STRING)
RETURNS OBJECT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.12'
HANDLER = 'extract_requirements'
AS
$$
import re

def extract_requirements(description):
    if not description:
        return {}

    requirements = {
        'education': [],
        'experience_years': None,
        'certifications': []
    }

    description_lower = description.lower()

    # Scraped markdown escapes punctuation ("B\.S\.", "3\-5 years") and adds bold markers
    plain = description.replace(chr(92), '').replace('*', '')

    # Short forms ("BS", "ME") must be followed by in/of/degree: alone they are everyday words
    if re.search(r"(?i:\bbachelor(?:['’]?s)?\b|\bb\.(?:s|a|e|sc|tech|com)\b|\bb\.?(?:sc|tech|com)\b|\bbca\b|\bbba\b)"
                 r"|\b(?:BS|BA|BE)\s+(?:in|of|degree)\b", plain):
        requirements['education'].append("Bachelor's Degree")

    # Bare "master" is not enough: "Scrum Master", "master data"
    if re.search(r"(?i:\bmaster['’]s\b|\bmasters\b|(?<!scrum )\bmaster (?:of|in|degree|preferred|required)\b|\bm\.(?:s|a|e|sc|tech|com|c\.a)\b"
                 r"|\bm\.?(?:sc|tech|com)\b|\bmca\b|\bmba\b|\bm\.b\.a\b)"
                 r"|\b(?:MS|MA|ME)\s+(?:in|of|degree)\b", plain):
        requirements['education'].append("Master's Degree")

    if re.search(r"(?i:\bph\.?\s?d\b|\bdoctorate\b|\bdoctoral\b)", plain):
        requirements['education'].append('PhD')

    # A number of years only counts when the text ties it to experience
    exp_pattern = re.compile(
        r"(?P<before>\b(?:exp(?:erience)?\b[^\n;\d]{0,40}|minimum(?: of)?|at least|min\.?)\s*)?"
        r"(?<![\d.])(?P<min>\d{1,2})\s*\+?\s*(?:(?:-|–|—|to)\s*(?P<max>\d{1,2})\s*\+?\s*)?"
        r"(?:years?|yrs?)\b['’]?"
        r"(?!\s*(?:old|ago|history|in business))"
        r"(?P<after>[^.\n;\d]{0,60}\bexp(?:erience)?\b|\s*(?:of\s+)?(?:working|hands-on)\b)?"
    )
    for exp_match in exp_pattern.finditer(plain.lower()):
        if not (exp_match.group('before') or exp_match.group('after')):
            continue
        min_years, max_years = exp_match.group('min'), exp_match.group('max')
        if max_years:
            requirements['experience_years'] = f"{min_years}-{max_years} years"
        else:
            requirements['experience_years'] = f"{min_years}+ years"
        break

    # Certifications
    if re.search(r'\b(aws certified|aws certification)\b', description_lower):
        requirements['certifications'].append('AWS Certified')

    if re.search(r'\b(pmp|project management professional)\b', description_lower):
        requirements['certifications'].append('PMP')

    if re.search(r'\b(scrum master|csm|certified scrum)\b', description_lower):
        requirements['certifications'].append('Scrum Master')

    if re.search(r'\b(azure certified|azure certification)\b', description_lower):
        requirements['certifications'].append('Azure Certified')

    return requirements
$$;

CREATE OR REPLACE FUNCTION extract_benefits_from_description(description STRING)
RETURNS ARRAY
LANGUAGE PYTHON
RUNTIME_VERSION = '3.12'
HANDLER = 'extract_benefits'
AS
$$
import re

def extract_benefits(description):
    if not description:
        return []

    benefits = []
    description_lower = description.replace(chr(92), '').replace('*', '').lower()

    benefit_patterns = {
        'Health Insurance': [r'health insurance', r'medical coverage', r'health benefits', r'medical insurance'],
        '401k/Retirement': [r'401\s?\(?k\)?', r'retirement (?:plan|benefit|saving)', r'\bpension (?:plan|scheme|benefit|contribution)', r'contributions? to pension', r'(?:,|\band) pension\s*(?:,|\.|and\b)'],
        'Remote Work': [r'remote work', r'work from home', r'\bwfh\b', r'remote-first', r'fully remote'],
        'Flexible Hours': [r'flexible hours', r'flexible schedule', r'flex time', r'flexible working'],
        'Paid Time Off': [r'paid time off', r'\bpto\b', r'vacation days', r'paid leave', r'unlimited pto'],
        'Professional Development': [r'professional development', r'learning (?:budget|allowance|stipend)', r'(?:education|tuition|certification) reimbursement', r'(?:training|conference) (?:budget|allowance|stipend|reimbursement)', r'(?:paid|free|sponsored) (?:training|certification)'],
        'Stock Options': [r'stock options?', r'\bequity (?:grant|compensation|package|options?|awards?|plan|program)', r'\b(?:company|employee|stock) equity\b', r'(?:bonus|salary|compensation|cash)(?:,| and| \+| &| or) equity\b', r'\brsus?\b', r'restricted stock', r'\besops?\b'],
        'Dental Insurance': [r'dental insurance', r'dental coverage'],
        'Vision Insurance': [r'vision insurance', r'vision coverage'],
        'Life Insurance': [r'life insurance'],
        'Parental Leave': [r'parental leave', r'maternity leave', r'paternity leave'],
        'Gym Membership': [r'gym membership', r'\bgym (?:access|benefit|reimbursement|allowance)', r'fitness (?:benefit|reimbursement|allowance|membership|program)', r'wellness (?:program|allowance|stipend)'],
        'Free Food': [r'free (?:lunch|food|meals?|snacks)', r'catered (?:meals|lunch)', r'(?:food|meals?|lunch|snacks) (?:is |are )?provided', r'\bmeals/snacks\b', r'\bfood (?:allowance|coupons?)'],
        'Commuter Benefits': [r'commut(?:er|ing) (?:benefit|assistance|allowance)', r'\btransport(?:ation)? (?:benefit|allowance|assistance|facility|provided|reimbursement)', r'\bcab (?:facility|service|allowance)', r'(?:free|on-?site|paid) parking', r'\bparking (?:allowance|benefit|provided)', r'commuter assistance']
    }

    for benefit, patterns in benefit_patterns.items():
        for pattern in patterns:
            if re.search(pattern, description_lower):
                if benefit not in benefits:
                    benefits.append(benefit)
                break

    return benefits
$$;

CREATE OR REPLACE PROCEDURE sp_python_extract_single_job(job_id_param INTEGER)
RETURNS STRING
LANGUAGE SQL
AS
$$
DECLARE
    description_text STRING;
    skills_array ARRAY;
    requirements_obj OBJECT;
    benefits_array ARRAY;
BEGIN
    -- Get job description
    SELECT DESCRIPTION INTO :description_text
    FROM JOBS
    WHERE JOB_ID = :job_id_param;

    IF (:description_text IS NULL) THEN
        RETURN 'Job ID ' || :job_id_param || ' has no description';
    END IF;

    -- Delete existing extractions
    DELETE FROM JOB_EXTRACTED_SKILLS WHERE JOB_ID = :job_id_param;
    DELETE FROM JOB_EXTRACTED_REQUIREMENTS WHERE JOB_ID = :job_id_param;
    DELETE FROM JOB_EXTRACTED_BENEFITS WHERE JOB_ID = :job_id_param;

    -- Extract and insert skills
    INSERT INTO JOB_EXTRACTED_SKILLS (JOB_ID, SKILL_ID, SKILL_NAME, MENTION_COUNT, CONFIDENCE_SCORE)
    SELECT JOB_ID, SKILL_ID, SKILL_NAME, MENTIONS, 0.8
    FROM (
        SELECT
            :job_id_param AS JOB_ID,
            sm.SKILL_ID,
            sm.SKILL_NAME,
            count_skill_mentions(:description_text, sm.SKILL_NAME, sm.ALIASES) AS MENTIONS
        FROM SKILLS_MASTER sm
    )
    WHERE MENTIONS > 0;

    -- Extract and insert requirements
    SELECT extract_requirements_from_description(:description_text) INTO :requirements_obj;

    -- Insert education
    INSERT INTO JOB_EXTRACTED_REQUIREMENTS (JOB_ID, REQUIREMENT_TYPE, REQUIREMENT_VALUE)
    SELECT :job_id_param, 'Education', f.VALUE::STRING
    FROM TABLE(FLATTEN(:requirements_obj:education)) f;

    -- Insert experience
    INSERT INTO JOB_EXTRACTED_REQUIREMENTS (JOB_ID, REQUIREMENT_TYPE, REQUIREMENT_VALUE)
    SELECT :job_id_param, 'Experience Years', :requirements_obj:experience_years::STRING
    WHERE :requirements_obj:experience_years IS NOT NULL;

    -- Insert certifications
    INSERT INTO JOB_EXTRACTED_REQUIREMENTS (JOB_ID, REQUIREMENT_TYPE, REQUIREMENT_VALUE)
    SELECT :job_id_param, 'Certification', f.VALUE::STRING
    FROM TABLE(FLATTEN(:requirements_obj:certifications)) f;

    -- Extract and insert benefits
    INSERT INTO JOB_EXTRACTED_BENEFITS (JOB_ID, BENEFIT_TYPE, BENEFIT_DESCRIPTION)
    SELECT
        :job_id_param,
        f.VALUE::STRING,
        f.VALUE::STRING || ' mentioned'
    FROM TABLE(FLATTEN(extract_benefits_from_description(:description_text))) f;

    RETURN 'Successfully extracted data for Job ID: ' || :job_id_param;

EXCEPTION
    WHEN OTHER THEN
        RETURN 'Error: ' || SQLERRM;
END;
$$;

-- ============================================================================
-- 5. Ingestion role
-- ============================================================================
CREATE ROLE IF NOT EXISTS INGESTION_ROLE;
GRANT ROLE INGESTION_ROLE TO ROLE SYSADMIN;

GRANT USAGE ON WAREHOUSE COMPUTE_WH TO ROLE INGESTION_ROLE;
GRANT USAGE ON DATABASE ITAS TO ROLE INGESTION_ROLE;
GRANT USAGE ON SCHEMA ITAS.DEV TO ROLE INGESTION_ROLE;
-- The procedure runs with its owner's rights, so the role needs no table privileges
GRANT READ, WRITE ON STAGE ITAS.DEV.SCRAPPED_JOBS TO ROLE INGESTION_ROLE;
GRANT USAGE ON PROCEDURE ITAS.DEV.SP_ETL_JOBS_PIPELINE(VARCHAR) TO ROLE INGESTION_ROLE;

-- ============================================================================
-- 6. Ingestion user (signs in with a key pair, not a password)
-- ============================================================================
-- An existing ITAS_INGEST user is kept as it is.
CREATE USER IF NOT EXISTS ITAS_INGEST
    TYPE = SERVICE
    DEFAULT_ROLE = INGESTION_ROLE
    DEFAULT_WAREHOUSE = COMPUTE_WH
    DEFAULT_NAMESPACE = 'ITAS.DEV';
GRANT ROLE INGESTION_ROLE TO USER ITAS_INGEST;

-- Paste the PUBLIC key between the quotes (never the private key). Left empty, this
-- step does nothing, and you can rerun the block later.
EXECUTE IMMEDIATE $$
DECLARE
    public_key STRING DEFAULT '';
    stmt STRING;
BEGIN
    public_key := REGEXP_REPLACE(public_key, '-----[A-Z ]+-----|[[:space:]]', '');
    IF (public_key = '') THEN
        RETURN 'No public key given: ITAS_INGEST cannot sign in with a key yet';
    END IF;
    IF (NOT REGEXP_LIKE(public_key, '[A-Za-z0-9+/=]+')) THEN
        RETURN 'Public key not set: it contains unexpected characters';
    END IF;
    stmt := 'ALTER USER ITAS_INGEST SET RSA_PUBLIC_KEY = ''' || public_key || '''';
    EXECUTE IMMEDIATE :stmt;
    RETURN 'Public key set';
END;
$$;

-- ============================================================================
-- 7. Check the result: every row should say OK
-- ============================================================================
WITH expected AS (
    SELECT column1 AS KIND, column2 AS NAME FROM VALUES
        ('TABLE', 'JOBS_LOAD'),
        ('TABLE', 'JOBS_STAGE'),
        ('TABLE', 'JOBS'),
        ('TABLE', 'BATCH_LOG'),
        ('TABLE', 'SKILLS_MASTER'),
        ('TABLE', 'JOB_EXTRACTED_SKILLS'),
        ('TABLE', 'JOB_EXTRACTED_REQUIREMENTS'),
        ('TABLE', 'JOB_EXTRACTED_BENEFITS'),
        ('VIEW', 'VW_JOB_SKILLS_SUMMARY'),
        ('VIEW', 'VW_TOP_SKILLS_BY_SALARY'),
        ('FUNCTION', 'COUNT_SKILL_MENTIONS'),
        ('FUNCTION', 'EXTRACT_REQUIREMENTS_FROM_DESCRIPTION'),
        ('FUNCTION', 'EXTRACT_BENEFITS_FROM_DESCRIPTION'),
        ('PROCEDURE', 'SP_ETL_JOBS_PIPELINE'),
        ('PROCEDURE', 'SP_PYTHON_EXTRACT_SINGLE_JOB'),
        ('STAGE', 'SCRAPPED_JOBS'),
        ('FILE FORMAT', 'MY_PIPE_FORMAT')
),
found AS (
    SELECT 'TABLE' AS KIND, TABLE_NAME AS NAME FROM ITAS.INFORMATION_SCHEMA.TABLES
        WHERE TABLE_SCHEMA = 'DEV' AND TABLE_TYPE = 'BASE TABLE'
    UNION SELECT 'VIEW', TABLE_NAME FROM ITAS.INFORMATION_SCHEMA.VIEWS WHERE TABLE_SCHEMA = 'DEV'
    UNION SELECT 'FUNCTION', FUNCTION_NAME FROM ITAS.INFORMATION_SCHEMA.FUNCTIONS WHERE FUNCTION_SCHEMA = 'DEV'
    UNION SELECT 'PROCEDURE', PROCEDURE_NAME FROM ITAS.INFORMATION_SCHEMA.PROCEDURES WHERE PROCEDURE_SCHEMA = 'DEV'
    UNION SELECT 'STAGE', STAGE_NAME FROM ITAS.INFORMATION_SCHEMA.STAGES WHERE STAGE_SCHEMA = 'DEV'
    UNION SELECT 'FILE FORMAT', FILE_FORMAT_NAME FROM ITAS.INFORMATION_SCHEMA.FILE_FORMATS WHERE FILE_FORMAT_SCHEMA = 'DEV'
)
SELECT e.KIND, e.NAME, IFF(f.NAME IS NULL, 'MISSING', 'OK') AS RESULT
FROM expected e
LEFT JOIN found f ON f.KIND = e.KIND AND f.NAME = e.NAME
UNION ALL
SELECT 'TEST', 'Skill list loaded', IFF(COUNT(*) >= 58, 'OK', 'FAILED') FROM SKILLS_MASTER
UNION ALL
SELECT 'TEST', 'Skill extraction', IFF(
    LISTAGG(SKILL_NAME, ',') WITHIN GROUP (ORDER BY SKILL_NAME) = '.NET,Apache Spark,C++', 'OK', 'FAILED')
FROM SKILLS_MASTER
WHERE count_skill_mentions('Skills: C++, VB.NET, PySpark', SKILL_NAME, ALIASES) > 0
UNION ALL
SELECT 'TEST', 'Experience extraction', IFF(
    extract_requirements_from_description('3-5 years of experience'):experience_years::STRING = '3-5 years', 'OK', 'FAILED')
ORDER BY RESULT, KIND, NAME;
