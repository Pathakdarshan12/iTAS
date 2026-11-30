from django.shortcuts import render
from home.models import Jobs
from django.shortcuts import render, redirect
from django.contrib.auth.views import LoginView, PasswordResetView, PasswordChangeView, PasswordResetConfirmView
from admin_material.forms import RegistrationForm, LoginForm, UserPasswordResetForm, UserSetPasswordForm, UserPasswordChangeForm
from django.contrib.auth import logout
from django.contrib.auth.decorators import login_required
from django.core.paginator import Paginator
from django.views.decorators.http import require_POST

JOBS_PER_PAGE = 50


# Pages
def index(request):
  return render(request, 'pages/index.html', { 'segment': 'index' })

@login_required
def resume_analyzer(request):
  return render(request, 'pages/resume_analyzer.html', { 'segment': 'resume_analyzer' })

@login_required
def job_search(request):
  # id breaks ties: every job in a batch shares the same jobs_scraped_at
  jobs = (Jobs.objects.only('title', 'company', 'location', 'site', 'job_url')
          .order_by('-jobs_scraped_at', 'id'))
  page = Paginator(jobs, JOBS_PER_PAGE).get_page(request.GET.get('page'))
  return render(request, 'pages/job_search.html', { 'segment': 'job_search', 'jobs': page })

@login_required
def notification(request):
  return render(request, 'pages/notifications.html', { 'segment': 'notification' })

@login_required
def profile(request):
  return render(request, 'pages/profile.html', { 'segment': 'profile' })

@login_required
def personal_info(request):
  return render(request, 'pages/personal_info.html', { 'segment': 'personal_info' })


# Authentication
class UserLoginView(LoginView):
  template_name = 'accounts/login.html'
  form_class = LoginForm

def register(request):
  if request.method == 'POST':
    form = RegistrationForm(request.POST)
    if form.is_valid():
      form.save()
      print('Account created successfully!')
      return redirect('/accounts/login/')
    else:
      print("Register failed!")
  else:
    form = RegistrationForm()

  context = { 'form': form }
  return render(request, 'accounts/register.html', context)

@require_POST
def logout_view(request):
  logout(request)
  return redirect('/accounts/login/')

class UserPasswordResetView(PasswordResetView):
  template_name = 'accounts/password_reset.html'
  form_class = UserPasswordResetForm

class UserPasswordResetConfirmView(PasswordResetConfirmView):
  template_name = 'accounts/password_reset_confirm.html'
  form_class = UserSetPasswordForm

class UserPasswordChangeView(PasswordChangeView):
  template_name = 'accounts/password_change.html'
  form_class = UserPasswordChangeForm

