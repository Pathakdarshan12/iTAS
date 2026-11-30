-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
-- Create Skills Master Table (Reference data)
-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS SKILLS_MASTER (
    SKILL_ID INTEGER AUTOINCREMENT PRIMARY KEY,
    SKILL_NAME STRING UNIQUE,
    SKILL_CATEGORY STRING,  -- Technical, Soft Skills, Tools, Languages, Frameworks, etc.
    ALIASES STRING,  -- Alternative names (e.g., "JS" for "JavaScript")
    CREATED_AT TIMESTAMP DEFAULT CURRENT_TIMESTAMP()
);

-- Safe to rerun: adds missing skills and refreshes the rest, keeping SKILL_IDs stable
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

-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
-- Create Extracted Skills Table
-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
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

-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
-- Create Extracted Requirements Table
-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS JOB_EXTRACTED_REQUIREMENTS (
    REQUIREMENT_ID INTEGER AUTOINCREMENT PRIMARY KEY,
    JOB_ID INTEGER,
    REQUIREMENT_TYPE STRING,  -- Education, Experience, Certification, Language
    REQUIREMENT_VALUE STRING,
    EXTRACTED_AT TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    FOREIGN KEY (JOB_ID) REFERENCES JOBS(JOB_ID)
);

-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
-- Create Extracted Benefits Table
-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS JOB_EXTRACTED_BENEFITS (
    BENEFIT_ID INTEGER AUTOINCREMENT PRIMARY KEY,
    JOB_ID INTEGER,
    BENEFIT_TYPE STRING,  -- Health Insurance, 401k, Remote, Flexible Hours, etc.
    BENEFIT_DESCRIPTION STRING,
    EXTRACTED_AT TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    FOREIGN KEY (JOB_ID) REFERENCES JOBS(JOB_ID)
);

-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
-- Create Analytics Views
-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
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
-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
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

-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
-- Create Python UDF for Skills Extraction
-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
-- Counts mentions of one SKILLS_MASTER row (its name or any alias) in a description,
-- so SKILLS_MASTER is the only skill list to maintain.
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

DROP FUNCTION IF EXISTS extract_skills_from_description(STRING);

-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
-- Create Python UDF for Requirements Extraction
-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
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

-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
-- Create Python UDF for Benefits Extraction
-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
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

-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
-- Create Error Log Table
-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
-- CREATE TABLE IF NOT EXISTS ERROR_LOG (
--     ERROR_ID INTEGER AUTOINCREMENT PRIMARY KEY,
--     JOB_ID INTEGER,
--     ERROR_MESSAGE STRING,
--     ERROR_TIME TIMESTAMP DEFAULT CURRENT_TIMESTAMP()
-- );

-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
-- Procedure to Extract Single Job using Python UDFs
-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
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

-- Extract for single job
-- CALL sp_python_extract_single_job(2);
-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
-- Rebuild extracted skills, benefits and requirements for all jobs
-- Safe to rerun. These tables are fully derived from JOBS, so each is replaced, and the
-- transaction keeps the old rows if any statement fails.
-- --------------------------------------------------------------------------------------------------------------------------------------------------------------
BEGIN TRANSACTION;

DELETE FROM JOB_EXTRACTED_SKILLS;
INSERT INTO JOB_EXTRACTED_SKILLS (JOB_ID, SKILL_ID, SKILL_NAME, MENTION_COUNT, CONFIDENCE_SCORE)
SELECT JOB_ID, SKILL_ID, SKILL_NAME, MENTIONS, 0.8
FROM (
    SELECT
        j.JOB_ID,
        sm.SKILL_ID,
        sm.SKILL_NAME,
        count_skill_mentions(j.DESCRIPTION, sm.SKILL_NAME, sm.ALIASES) AS MENTIONS
    FROM JOBS j
    CROSS JOIN SKILLS_MASTER sm
)
WHERE MENTIONS > 0;

DELETE FROM JOB_EXTRACTED_BENEFITS;
INSERT INTO JOB_EXTRACTED_BENEFITS (JOB_ID, BENEFIT_TYPE, BENEFIT_DESCRIPTION, EXTRACTED_AT )
SELECT
    j.JOB_ID,
    f.VALUE::STRING AS BENEFIT,
    f.VALUE::STRING || ' mentioned' AS BENEFIT_DESCRIPTION,
    current_timestamp
FROM JOBS j,
     TABLE(FLATTEN(extract_benefits_from_description(j.DESCRIPTION))) f;

DELETE FROM JOB_EXTRACTED_REQUIREMENTS;
INSERT INTO JOB_EXTRACTED_REQUIREMENTS (JOB_ID, REQUIREMENT_TYPE, REQUIREMENT_VALUE)
WITH req AS (
    SELECT
        j.JOB_ID,
        extract_requirements_from_description(j.DESCRIPTION) AS req_obj
    FROM JOBS j
)
-- Education
SELECT
    r.JOB_ID,
    'Education' AS REQUIREMENT_TYPE,
    f.VALUE::STRING AS REQUIREMENT_VALUE
FROM req r,
TABLE(FLATTEN(r.req_obj:education)) f

UNION ALL

-- Experience
SELECT
    r.JOB_ID,
    'Experience Years',
    r.req_obj:experience_years::STRING
FROM req r
WHERE r.req_obj:experience_years IS NOT NULL

UNION ALL

-- Certifications
SELECT
    r.JOB_ID,
    'Certification',
    f.VALUE::STRING
FROM req r,
     TABLE(FLATTEN(r.req_obj:certifications)) f;

COMMIT;
