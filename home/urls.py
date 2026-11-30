from django.urls import path
from . import views

urlpatterns = [
    path('', views.index, name='index'),
    path('job_list/', views.job_search, name='job_list'),
    path('job_search/', views.job_search, name='job_search'),
    path('job_track/', views.job_track, name='job_track'),
    path('resume_analyzer/', views.resume_analyzer, name='resume_analyzer'),
    # Override admin_material's public versions of these pages
    path('notification/', views.notification, name='notification'),
    path('profile/', views.profile, name='profile'),
    path('personal_info/', views.personal_info, name='personal_info'),
    # POST only, so another site can't log users out with a link or image
    path('accounts/logout/', views.logout_view, name='logout'),
    path('admin/logout/', views.logout_view),
]
