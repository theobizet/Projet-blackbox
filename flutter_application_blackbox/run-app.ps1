# Script pour lancer l'app avec les bonnes configurations Supabase
# Usage: .\run-app.ps1

$SUPABASE_URL = "https://rfxoywpjafvwbdopsvmh.supabase.co"
$SUPABASE_KEY = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InJmeG95d3BqYWZ2d2Jkb3Bzdm1oIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NjQ3OTc2MjIsImV4cCI6MjA4MDM3MzYyMn0.AtigBAYnSP5RujQgmOJcNVltoCnv69S4Z4O88j_tn8A"
$DEVICE_ID = "2306EPN60G"

Write-Host "🚀 Lancement de l'app sur $DEVICE_ID..." -ForegroundColor Green
Write-Host "📡 Supabase URL: $SUPABASE_URL" -ForegroundColor Cyan

flutter run -d $DEVICE_ID `
  --dart-define=SUPABASE_URL="$SUPABASE_URL" `
  --dart-define=SUPABASE_KEY="$SUPABASE_KEY"
