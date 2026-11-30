"""
Django Management Command for ATS Resume Scanner

File structure:
your_project/
    home/
        management/
            commands/
                ats_resume_scan.py  <- This file

Usage:
    python manage.py ats_resume_scan path/to/resume.pdf
"""
from datetime import timezone, datetime

import PyPDF2
from django.core.management.base import BaseCommand, CommandError
import re
import os
from collections import Counter

MONTHS = ('jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec')

_MONTH = (r'(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?'
          r'|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)')
_DATE = rf"(?:\b{_MONTH}\.?,?\s*(?:19|20)\d{{2}}|(?<!\d)(?:0?[1-9]|1[0-2])/(?:19|20)\d{{2}}|(?<!\d)(?:19|20)\d{{2}})"
DATE_RANGE = re.compile(rf"({_DATE})\s*(?:-|–|—|\bto\b)\s*({_DATE}|present|current)(?!\d)")

PHONE = re.compile(
    r'(?<!\d)(?:'
    r'(?:\+?\d{1,3}[ .-]?)?'
    r'(?:\(\d{3}\)[ .-]?\d{3}[ .-]?\d{4}|\d{3}[ .-]\d{3}[ .-]\d{4}|\d{5}[ -]?\d{5})'
    r'|\+\d{1,3}(?:[ .-]?\(?\d{1,5}\)?){2,5}'
    r')(?!\d)'
)

# Places accepted after "City, ". A list is needed because skills such as
# "Python, DB" have exactly the same shape as "Austin, TX".
REGIONS = (
    'Andhra Pradesh', 'Arunachal Pradesh', 'Assam', 'Bihar', 'Chhattisgarh', 'Delhi', 'Goa', 'Gujarat',
    'Haryana', 'Himachal Pradesh', 'Jharkhand', 'Karnataka', 'Kerala', 'Madhya Pradesh', 'Maharashtra',
    'Manipur', 'Meghalaya', 'Mizoram', 'Nagaland', 'Odisha', 'Punjab', 'Rajasthan', 'Sikkim', 'Tamil Nadu',
    'Telangana', 'Tripura', 'Uttar Pradesh', 'Uttarakhand', 'West Bengal',
    'India', 'USA', 'United States', 'UK', 'United Kingdom', 'Canada', 'Australia', 'Germany', 'France',
    'Ireland', 'Netherlands', 'Singapore', 'UAE', 'United Arab Emirates',
) + tuple('AL AK AZ AR CA CO CT DE FL GA HI ID IL IN IA KS KY LA ME MD MA MI MN MS MO MT NE NV NH NJ '
          'NM NY NC ND OH OK OR PA RI SC SD TN TX UT VT VA WA WV WI WY DC'.split())
LOCATION = re.compile(r'\b[A-Z][a-z]+(?: [A-Z][a-z]+){0,2}, *(?:%s)\b' % '|'.join(sorted(REGIONS, key=len, reverse=True)))

# Skills that are also ordinary letters or words. They only count when written
# in this exact case and standing alone in a list ("Python, R, Go").
AMBIGUOUS_SKILLS = {'c': 'C', 'r': 'R', 'go': 'Go|GO'}
_LIST_START = r"(?:^|[,;:|/•·(\[]|\s&\s|(?:^|\s)[-–]\s|\band\b|\bor\b)"
_LIST_END = r"(?:$|[,;|/•·)\]]|\.(?:\s|$)|\s&\s|\s(?:and|or|programming|language|developer)\b)"

# Words allowed beside a section name, e.g. "Education & Certifications"
HEADER_MODIFIERS = {'and', '&', 'key', 'relevant', 'career', 'personal', 'academic', 'professional',
                    'executive', 'industry', 'achievements', 'tools', 'soft', 'training', 'courses'}

DEGREES = {
    'Bachelor': r"(?i:\bbachelor(?:['’]?s)?\b|\bb\.(?:s|a|e|sc|tech|com)\b|\bb\.?(?:sc|tech|com)\b|\bbca\b|\bbba\b)"
                r"|\b(?:BS|BA|BE)\s+(?:in|of|degree)\b",
    'Master': r"(?i:\bmaster['’]s\b|\bmasters\b|\bmaster (?:of|in|degree)\b|\bm\.(?:s|a|e|sc|tech|com|c\.a)\b"
              r"|\bm\.?(?:sc|tech|com)\b|\bmca\b|\bmba\b|\bm\.b\.a\b)"
              r"|\b(?:MS|MA|ME)\s+(?:in|of|degree)\b",
    'PhD': r"(?i:\bph\.?\s?d\b|\bdoctorate\b)",
    'Associate': r"(?i:\bassociate['’]s\b|\bassociates?(?: degree\b| of (?:arts|science|applied)\b)|\ba\.(?:s|a)\.)",
}


def _month_index(text, today):
    """Return (months since year 0, has_month) for a matched date."""
    if text in ('present', 'current'):
        return today.year * 12 + today.month - 1, True
    year = int(text[-4:])
    if '/' in text:
        return year * 12 + int(text.split('/')[0]) - 1, True
    if text[:3] in MONTHS:
        return year * 12 + MONTHS.index(text[:3]), True
    return year * 12, False


def months_covered(ranges, today=None):
    """Total months across date ranges, counting overlapping jobs once."""
    today = today or datetime.now()
    now = today.year * 12 + today.month  # exclusive end of the current month
    spans = []
    for start_text, end_text in ranges:
        start, _ = _month_index(start_text, today)
        end, has_month = _month_index(end_text, today)
        end = min(end + (1 if has_month else 0), now)
        if end > start:
            spans.append((start, end))
    total, covered_to = 0, 0
    for start, end in sorted(spans):
        total += max(0, end - max(start, covered_to))
        covered_to = max(covered_to, end)
    return total


class IndustryATSScanner:
    """Professional ATS Resume Scanner"""

    def __init__(self):
        self.technical_skills = {
            'programming': ['python', 'java', 'javascript', 'typescript', 'c', 'c++', 'c#', 'ruby', 'php', 'swift', 'kotlin', 'go', 'rust', 'scala', 'r', 'matlab', 'perl', 'dart', 'bash', 'powershell', 'objective-c'],
            'web_frontend': ['react', 'react.js', 'angular', 'vue', 'vue.js', 'svelte', 'next.js', 'nuxt.js', 'html', 'html5', 'css', 'css3', 'sass', 'scss', 'jquery', 'bootstrap', 'tailwind', 'material-ui', 'redux', 'webpack', 'vite'],
            'web_backend': ['node.js', 'express', 'django', 'flask', 'spring', 'spring boot', 'asp.net', 'asp.net core', 'rails', 'ruby on rails', 'laravel', 'fastapi', 'nest.js', 'hapi.js', 'koa.js', 'graphql', 'rest api'],
            'databases': ['sql', 'mysql', 'postgresql', 'sqlite', 'mongodb', 'redis','elasticsearch', 'oracle', 'sql server', 'dynamodb', 'cassandra','neo4j', 'couchdb', 'firebase', 'snowflake', 'redshift', 'bigquery'],
            'cloud': ['aws', 'amazon web services', 'azure', 'gcp', 'google cloud', 'ec2', 's3', 'lambda', 'cloudfront', 'ecs', 'eks', 'cloud run', 'app engine', 'azure devops', 'firebase', 'heroku'],

            'devops': [
                'docker', 'kubernetes', 'k8s', 'jenkins', 'gitlab', 'github actions',
                'ci/cd', 'terraform', 'ansible', 'puppet', 'chef', 'prometheus',
                'grafana', 'helm', 'istio', 'nginx', 'apache'
            ],

            'data_science': [
                'machine learning', 'deep learning', 'tensorflow', 'pytorch',
                'scikit-learn', 'pandas', 'numpy', 'scipy', 'matplotlib', 'seaborn',
                'data analysis', 'nlp', 'computer vision', 'opencv', 'keras',
                'huggingface transformers'
            ],

            'mobile': [
                'android', 'ios', 'flutter', 'react native', 'swiftui', 'kotlin',
                'xamarin'
            ],

            'big_data': [
                'hadoop', 'spark', 'pyspark', 'kafka', 'hive', 'airflow', 'beam',
                'databricks'
            ],

            'testing': [
                'selenium', 'jest', 'mocha', 'chai', 'junit', 'pytest', 'cypress',
                'postman', 'k6'
            ],

            'tools': [
                'git', 'jira', 'bitbucket', 'vs code', 'intellij', 'postman',
                'figma', 'linux', 'ubuntu'
            ]
        }

        self.all_skills = []
        for skills in self.technical_skills.values():
            self.all_skills.extend(skills)

        self.soft_skills = ['leadership', 'communication', 'teamwork', 'problem solving',
                            'critical thinking', 'analytical', 'collaborative']

        self.section_headers = [
            'experience', 'work experience', 'professional experience',
            'education', 'academic background',
            'skills', 'technical skills', 'core competencies',
            'projects', 'certifications', 'summary', 'objective', 'additional information',
        ]

    def extract_text_from_pdf(self, file_path):
        if not PyPDF2:
            raise ImportError("PyPDF2 not installed. Run: pip install PyPDF2")
        text = ""
        try:
            with open(file_path, 'rb') as file:
                pdf_reader = PyPDF2.PdfReader(file)
                for page in pdf_reader.pages:
                    text += page.extract_text() + "\n"
        except Exception as e:
            raise Exception(f"Error reading PDF: {e}")
        return text

    def extract_text_from_txt(self, file_path):
        try:
            with open(file_path, 'r', encoding='utf-8') as file:
                return file.read()
        except Exception as e:
            raise Exception(f"Error reading TXT: {e}")

    def read_resume(self, file_path):
        if not os.path.exists(file_path):
            raise FileNotFoundError(f"File not found: {file_path}")
        ext = os.path.splitext(file_path)[1].lower()
        if ext == '.pdf':
            return self.extract_text_from_pdf(file_path)
        elif ext == '.txt':
            return self.extract_text_from_txt(file_path)
        else:
            raise ValueError(f"Unsupported format: {ext}")

    def extract_contact_info(self, text):
        email_pattern = r'\b[A-Za-z0-9._%+-]{1,64}@[A-Za-z0-9.-]{1,255}\.[A-Za-z]{2,24}\b'
        emails = re.findall(email_pattern, text)

        phones = [p.strip() for p in PHONE.findall(text.replace('\xa0', ' '))
                  if 10 <= len(re.sub(r'\D', '', p)) <= 15]

        linkedin = re.findall(r'linkedin\.com/in/[\w-]+', text.lower())
        github = re.findall(r'github\.com/[\w-]+', text.lower())

        lines = [line.strip() for line in text.split('\n') if line.strip()]
        name = lines[0] if lines else "Not found"

        # Only the top of the resume: later lines are schools and employers
        location = LOCATION.search('\n'.join(lines[1:8]))

        return {
            'name': name,
            'emails': list(dict.fromkeys(emails)),
            'phones': list(dict.fromkeys(phones)),
            'linkedin': linkedin,
            'github': github,
            'location': location.group() if location else None
        }

    def match_header(self, line):
        """Return (section, inline content) if the line is a section header, else None."""
        head, _, rest = line.partition(':')
        head = re.sub(r'\s+', ' ', head.lower()).strip(' \t•·●▪*-–—_=#|')
        words = head.split()
        if not words or len(words) > 5:
            return None
        allowed = HEADER_MODIFIERS.union(*(h.split() for h in self.section_headers))
        if not all(w.strip(',/') in allowed for w in words):
            return None
        found = [(m.start(), -len(h), h) for h in self.section_headers
                 for m in [re.search(r'\b' + h + r'\b', head)] if m]
        # First section named wins; at the same position the longest name wins
        return (min(found)[2], rest.strip()) if found else None

    def detect_sections(self, text):
        content = {}
        current_section = None

        for line in text.split('\n'):
            header = self.match_header(line)
            if header:
                current_section, rest = header
                # A repeated header extends its section instead of replacing it
                lines = content.setdefault(current_section, [])
                if rest:
                    lines.append(rest)
            elif current_section:
                content[current_section].append(line)

        return {section: '\n'.join(lines) for section, lines in content.items()}

    @staticmethod
    def graduation_years(education_text):
        """Years studies ended: a date range counts as its end year."""
        text = education_text.lower()
        years = [end[-4:] for _, end in DATE_RANGE.findall(text) if end[-4:].isdigit()]
        years += re.findall(r'(?<!\d)(?:19|20)\d{2}(?!\d)', DATE_RANGE.sub(' ', text))
        return sorted(set(years))

    def extract_education(self, text, education_text=''):
        found = [degree for degree, pattern in DEGREES.items() if re.search(pattern, text)]

        years = re.findall(r'(?<!\d)(?:19|20)\d{2}(?!\d)', text)
        gpa_match = re.findall(r'gpa[:\s]+(\d\.\d+)', text.lower())

        return {
            'degrees': found,
            'years': sorted(set(years)),
            'graduation_years': self.graduation_years(education_text),
            'gpa': gpa_match[0] if gpa_match else None
        }

    def extract_experience(self, text, work_text=None):
        """work_text limits dated experience to job history, so degrees don't count."""
        exp_patterns = [
            r'(?<!\d)(\d{1,2})\+?\s*years?\s*(?:of\s*)?experience',
            r'experience\s*(?:of\s*)?(\d{1,2})\+?\s*years?'
        ]

        years = []
        for pattern in exp_patterns:
            matches = re.findall(pattern, text.lower())
            years.extend([int(y) for y in matches])

        date_ranges = DATE_RANGE.findall(text.lower())
        work_ranges = date_ranges if work_text is None else DATE_RANGE.findall(work_text.lower())
        years_from_dates = round(months_covered(work_ranges) / 12, 1)

        return {
            'years_mentioned': max(years) if years else None,
            'years_from_dates': years_from_dates,
            'total_years': max([years_from_dates] + years),
            'date_ranges': len(date_ranges)
        }

    @staticmethod
    def has_skill(skill, text):
        if skill in AMBIGUOUS_SKILLS:
            pattern = rf"{_LIST_START}[ \t]{{0,5}}(?:{AMBIGUOUS_SKILLS[skill]})(?={_LIST_END})"
            return (re.search(pattern, text, re.MULTILINE) is not None
                    or (skill == 'go' and re.search(r'\bgolang\b', text, re.IGNORECASE) is not None))
        # \b fails beside symbols ("C++"), so check the neighbouring characters instead
        plural = 's?' if skill[-1].isalpha() and len(skill) > 2 else ''
        pattern = r'(?<!\w)' + re.escape(skill) + plural + r'(?![\w+#])'
        return re.search(pattern, text, re.IGNORECASE) is not None

    def extract_skills(self, text):
        text_lower = text.lower()
        technical = []
        soft = []
        categories = {}

        for category, skills in self.technical_skills.items():
            cat_skills = []
            for skill in skills:
                if self.has_skill(skill, text):
                    technical.append(skill)
                    cat_skills.append(skill)
            if cat_skills:
                categories[category] = cat_skills

        for skill in self.soft_skills:
            if re.search(r'\b' + re.escape(skill) + r'\b', text_lower):
                soft.append(skill)

        return {
            'technical': list(set(technical)),
            'soft': list(set(soft)),
            'by_category': categories,
            'total': len(set(technical)) + len(set(soft))
        }

    def check_achievements(self, text):
        patterns = [
            r'(?<!\d)\d+%',
            r'\$\d+',
            r'increased.{0,200}(?<!\d)\d{1,20}',
            r'decreased.{0,200}(?<!\d)\d{1,20}',
            r'improved.{0,200}(?<!\d)\d{1,20}',
            r'reduced.{0,200}(?<!\d)\d{1,20}'
        ]

        achievements = []
        for pattern in patterns:
            achievements.extend(re.findall(pattern, text.lower()))

        return {
            'has_achievements': len(achievements) > 0,
            'count': len(achievements),
            'examples': achievements[:5]
        }

    def calculate_keywords(self, text, top_n=20):
        words = re.findall(r'\b[a-zA-Z+#.-]{3,}\b', text.lower())
        stop_words = {'the', 'a', 'an', 'and', 'or', 'but', 'in', 'on', 'at', 'to',
                      'for', 'of', 'with', 'by', 'from', 'as', 'is', 'was', 'are'}
        filtered = [w for w in words if w not in stop_words]
        freq = Counter(filtered)
        return dict(freq.most_common(top_n))

    def scan_resume(self, file_path):
        resume_text = self.read_resume(file_path)

        if not resume_text or len(resume_text) < 100:
            return {"error": "Insufficient text extracted"}

        contact = self.extract_contact_info(resume_text)
        sections = self.detect_sections(resume_text)
        education_text = '\n'.join(sections.get(name, '') for name in ('education', 'academic background'))
        education = self.extract_education(resume_text, education_text)
        work_text = '\n'.join(body for name, body in sections.items() if 'experience' in name)
        experience = self.extract_experience(resume_text, work_text)
        skills = self.extract_skills(resume_text)
        achievements = self.check_achievements(resume_text)
        keywords = self.calculate_keywords(resume_text)

        # Calculate score (15 + 20 + 10 + 20 + 25 + 10 = 100)
        score = 0
        score += 15 if (contact['emails'] and contact['phones']) else 5
        score += min(20, len(sections) * 4)
        score += 10 if education['degrees'] else 5
        score += min(20, experience['total_years'] * 2)
        score += min(25, len(skills['technical']) * 2)
        score += 10 if achievements['has_achievements'] else 0


        return {
            'score': round(min(100, score), 1),
            'contact': contact,
            'sections': list(sections.keys()),
            'education': education,
            'experience': experience,
            'skills': skills,
            'achievements': achievements,
            'keywords': keywords,
            'word_count': len(resume_text.split()),
            'character_count': len(resume_text)
        }


class Command(BaseCommand):
    help = 'Scan resume with ATS and store results in database'

    def add_arguments(self, parser):
        parser.add_argument('file_path', type=str, help='Path to resume file')
        parser.add_argument('--detailed', action='store_true', help='Show detailed analysis')
        parser.add_argument('--no-save', action='store_true', help='Don\'t save to database')

    def handle(self, *args, **options):
        file_path = options['file_path']
        detailed = options.get('detailed', False)
        no_save = options.get('no_save', False)

        # Redirected output on Windows uses a legacy code page that can't encode the
        # emoji below; substitute them rather than crash after the resume is saved
        for stream in (self.stdout, self.stderr):
            if hasattr(stream, 'reconfigure'):
                stream.reconfigure(errors='replace')

        self.stdout.write(self.style.SUCCESS('\n' + '=' * 70))
        self.stdout.write(self.style.SUCCESS('ATS RESUME SCANNER - WITH DATABASE STORAGE'))
        self.stdout.write(self.style.SUCCESS('=' * 70 + '\n'))

        try:
            # Import model here to avoid circular imports
            from home.models import Resume

            scanner = IndustryATSScanner()
            results = scanner.scan_resume(file_path)

            if 'error' in results:
                raise CommandError(results['error'])

            # Save to database
            if not no_save:
                resume_obj = Resume.objects.create(
                    # File info
                    file_name=os.path.basename(file_path),
                    file_path=file_path,
                    scanned_at=datetime.now(),

                    # ATS Score
                    ats_score=results['score'],

                    # Contact
                    candidate_name=results['contact']['name'],
                    email=results['contact']['emails'][0] if results['contact']['emails'] else None,
                    phone=results['contact']['phones'][0] if results['contact']['phones'] else None,
                    linkedin_url=f"https://{results['contact']['linkedin'][0]}" if results['contact'][
                        'linkedin'] else None,
                    github_url=f"https://{results['contact']['github'][0]}" if results['contact']['github'] else None,
                    location=results['contact']['location'],

                    # Education
                    degrees=results['education']['degrees'],
                    graduation_years=results['education']['graduation_years'],
                    gpa=results['education']['gpa'],

                    # Experience
                    years_of_experience=int(results['experience']['total_years']),
                    total_jobs=results['experience']['date_ranges'],

                    # Skills
                    technical_skills=results['skills']['technical'],
                    soft_skills=results['skills']['soft'],
                    skills_by_category=results['skills']['by_category'],
                    total_skills_count=results['skills']['total'],

                    # Sections
                    sections_detected=results['sections'],
                    has_summary='summary' in results['sections'] or 'objective' in results['sections'],
                    has_experience_section=any('experience' in s for s in results['sections']),
                    has_education_section=any(s in results['sections'] for s in ('education', 'academic background')),
                    has_skills_section=any(s in results['sections'] for s in (
                        'skills', 'technical skills', 'core competencies')),

                    # Achievements
                    has_quantifiable_achievements=results['achievements']['has_achievements'],
                    achievement_count=results['achievements']['count'],
                    top_keywords=results['keywords'],

                    # Stats
                    word_count=results['word_count'],
                    character_count=results['character_count'],

                    # Full data
                    full_scan_data=results
                )

                self.stdout.write(self.style.SUCCESS(f'\n✅ Resume saved to database (ID: {resume_obj.id})'))

            # Display results
            score = results['score']
            self.stdout.write(f"\n{'OVERALL ATS SCORE':=^70}")

            if score >= 80:
                self.stdout.write(self.style.SUCCESS(f"\n🎯 SCORE: {score}/100"))
                self.stdout.write(self.style.SUCCESS("✅ EXCELLENT - Highly ATS-compatible\n"))
            elif score >= 60:
                self.stdout.write(self.style.WARNING(f"\n🎯 SCORE: {score}/100"))
                self.stdout.write(self.style.WARNING("⚠️  GOOD - ATS-compatible with improvements\n"))
            else:
                self.stdout.write(self.style.ERROR(f"\n🎯 SCORE: {score}/100"))
                self.stdout.write(self.style.ERROR("❌ NEEDS WORK - Requires optimization\n"))

            # Contact Info
            self.stdout.write(f"\n{'CONTACT INFORMATION':-^70}")
            contact = results['contact']
            self.stdout.write(f"Name: {contact['name']}")

            if contact['emails']:
                self.stdout.write(self.style.SUCCESS(f"✓ Email: {', '.join(contact['emails'])}"))
            else:
                self.stdout.write(self.style.ERROR("✗ Email: NOT FOUND"))

            if contact['phones']:
                self.stdout.write(self.style.SUCCESS(f"✓ Phone: {', '.join(contact['phones'])}"))
            else:
                self.stdout.write(self.style.ERROR("✗ Phone: NOT FOUND"))

            # Skills Summary
            self.stdout.write(f"\n{'SKILLS SUMMARY':-^70}")
            skills = results['skills']
            self.stdout.write(f"Total Skills: {skills['total']}")
            self.stdout.write(f"Technical: {len(skills['technical'])}")
            if detailed:
                self.stdout.write(f"Skills: {', '.join(skills['technical'][:10])}")

            # Achievements
            self.stdout.write(f"\n{'ACHIEVEMENTS':-^70}")
            ach = results['achievements']
            if ach['has_achievements']:
                self.stdout.write(self.style.SUCCESS(f"✓ {ach['count']} quantifiable achievements"))
            else:
                self.stdout.write(self.style.WARNING("⚠️  No quantifiable achievements"))

            self.stdout.write(f"\n{'=' * 70}\n")

            if not no_save:
                self.stdout.write(self.style.SUCCESS(f"✅ Data stored in database"))
                self.stdout.write(f"   Access via Django admin or Resume.objects.get(id={resume_obj.id})\n")

        except ImportError as e:
            if 'Resume' in str(e):
                raise CommandError(
                    "Resume model not found. Please add the Resume model to home/models.py\n"
                    "See the model definition in the comments at the top of this file."
                )
            raise CommandError(f"Missing dependency: {e}")
        except Exception as e:
            raise CommandError(f"Error: {str(e)}")