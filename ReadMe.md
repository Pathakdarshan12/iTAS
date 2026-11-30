
# Intelligent Talent Acquisition System

<p align="center">
   <img src="screenshots/itas.png">
</p>

This project is a mini-project developed as part of the Master's in Computer Application program at Pimpri Chinchwad College of Engineering, Nigadi, Pune, affiliated with Savitribai Phule University Pune. The goal of this project is to create an "Intelligent Talent Acquisition System" using advanced technologies to streamline the recruitment process.

## Table of Contents

- [Introduction](#introduction)
- [Features](#features)
- [Technologies Used](#technologies-used)
- [System Requirements](#system-requirements)
- [Installation](#installation)
- [Usage](#usage)
- [Folder Structure](#folder-structure)
- [Database Design](#database-design)
- [Contributing](#contributing)
- [Authors](#authors)
- [License](#license)

## Introduction

The "Intelligent Talent Acquisition System" aims to revolutionize the hiring process by leveraging deep learning and machine learning techniques to automate and optimize various aspects of recruitment, including resume parsing, skill matching, and interview scheduling. This system provides a user-friendly interface for recruiters and enhances the efficiency and accuracy of candidate assessment.

## Features

- **Automated Resume Parsing:** Utilizes deep learning models for accurate extraction of candidate information from resumes.
- **Dynamic Skill Matching Algorithms:** Machine learning algorithms dynamically match candidate skills with job requirements.
- **Intuitive Recruitment Dashboard:** Provides an easy-to-use interface for managing job postings, candidate profiles, and interview scheduling.
- **Predictive Analytics:** Estimates time-to-hire to aid in workforce planning and management.
- **Security Measures:** Implements robust security features such as data encryption, user authentication, and access control.

## Technologies Used

- **Frontend:** HTML, CSS, JavaScript, Bootstrap
- **Backend:** Django, Python, PostgreSQL
- **Data Pipeline:** JobSpy, Snowflake
- **Deep Learning:** Transformers, Gemma-7b, HuggingFace, TensorFlow, PyTorch
- **Tools:** Gradio, VSCode, GitHub, Colab

### Hardware Requirements

- Windows Operating System
- 256 MB RAM
- 10 GB Hard Disk

### Software Requirements

- Python 3.11
- Django
- PostgreSQL
- Snowflake (optional, for the job pipeline)
- HTML, CSS, JavaScript

## Installation

1. Clone the repository:
   ```
   git clone https://github.com/Pathakdarshan12/iTAS.git
   ```

2. Navigate into the project directory:
   ```
   cd iTAS
   ```

3. Create a virtual environment and install dependencies:
   ```
   python -m venv venv
   venv\Scripts\activate
   pip install -r requirements.txt
   ```

4. Create a `.env` file in the project root (never commit it):
   ```
   DEBUG=True
   SECRET_KEY=<long random string>
   ALLOWED_HOSTS=localhost,127.0.0.1

   DB_NAME=itas
   DB_USER=<user>
   DB_PASSWORD=<password>
   DB_HOST=localhost
   DB_PORT=5432

   # Only needed for scrape_jobs
   SNOWFLAKE_ACCOUNT=<account>
   SNOWFLAKE_USER=<user>
   SNOWFLAKE_PASSWORD=<password>
   SNOWFLAKE_ROLE=INGESTION_ROLE
   SNOWFLAKE_WAREHOUSE=COMPUTE_WH
   SNOWFLAKE_DATABASE=ITAS
   SNOWFLAKE_SCHEMA=DEV
   ```
   In production set `DEBUG=False` and your own `ALLOWED_HOSTS`, then run `python manage.py collectstatic`.

## Usage

1. Create the PostgreSQL database named in `.env`, then check the connection and run migrations:
   ```
   python manage.py check_db_connection
   python manage.py migrate
   python manage.py createsuperuser
   ```

2. Start the Django development server:
   ```
   python manage.py runserver
   ```

3. Access the application at `http://localhost:8000` in your web browser.

### Commands

| Command | Purpose |
|---|---|
| `python manage.py scrape_jobs` | Scrape jobs into PostgreSQL and Snowflake |
| `python manage.py ats_resume_scan resume.pdf` | Score a resume (`--no-save` to skip the database) |
| `python snowflake/check_pipeline.py --role <role>` | Test the Snowflake SQL in a throwaway schema |

## Folder Structure

```
intelligent-talent-acquisition/
│
├── README.md
├── requirements.txt
├── manage.py
├── core/
│   ├── __init__.py
│   ├── settings.py
│   ├── urls.py
│   └── ...
└── home/
    ├── migrations/
    ├── templates/
    ├── views.py
    ├── models.py
    └── ...
```

## Database Design

The database schema includes tables for storing candidate information, job requirements, interview schedules, etc. Refer to `home/models.py` for detailed database models.

## Contributing

Contributions are welcome! Please fork the repository and submit a pull request with your improvements.

## Authors

- **Mr. Darshan S. Pathak** - [GitHub](https://github.com/Pathakdarshan12)
                            - [LinkedIn](https://www.linkedin.com/in/pathakdarshan12/)
                            - [Gmail](mailto:pathakdarshan@gmail.com)


## License

This project is licensed under the [MIT License](https://opensource.org/licenses/MIT).

## Contact
<p align="left">
<a href="https://pathakdarshan12.github.io/Portfolio/" target="blank">
    <img align="center" src="https://github.com/Pathakdarshan12/Pathakdarshan12/blob/main/assets/icons/portfolio_icon.ico" alt="portfolio" height="40" width="40" />
</a>
<a href="https://www.linkedin.com/in/pathakdarshan12/" target="blank">
    <img align="center" src="https://github.com/tandpfun/skill-icons/blob/main/icons/LinkedIn.svg" alt="linkedin" height="30" width="40" />
</a>
<a href="https://x.com/_Pathak_Darshan" target="blank">
    <img align="center" src="https://github.com/tandpfun/skill-icons/blob/main/icons/Twitter.svg" alt="twitter" height="30" width="40" />
</a>
<a href="https://www.instagram.com/pathakdarshan12/" target="blank">
    <img align="center" src="https://github.com/tandpfun/skill-icons/blob/main/icons/Instagram.svg" alt="instagram" height="30" width="40" />
</a>
<a href="mailto:pathakdarshan12@gmail.com" target="blank">
    <img align="center" src="https://github.com/tandpfun/skill-icons/blob/main/icons/Gmail-Dark.svg" alt="gmail" height="30" width="40" />
</a>
</p>

![](https://komarev.com/ghpvc/?username=Pathakdarshan12&style=plastic)