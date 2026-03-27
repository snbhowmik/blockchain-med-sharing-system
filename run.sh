#!/bin/bash

# Function to kill background processes on exit
cleanup() {
    echo "🛑 Stopping all services..."
    kill $(jobs -p) 2>/dev/null
    exit
}

trap cleanup SIGINT SIGTERM

echo "🏥 Starting C.A.R.E. System..."

# Add virtual environment support if it exists (for all Python tools)
if [ -f "venv/bin/activate" ]; then
    source venv/bin/activate
fi

# Clean up potentially conflicting processes
echo "🧹 Cleaning up old processes..."
fuser -k 8000/tcp 2>/dev/null || true
fuser -k 3000/tcp 2>/dev/null || true
fuser -k 5173/tcp 2>/dev/null || true
fuser -k 8501/tcp 2>/dev/null || true

# 1. Start Backend
echo "🚀 Starting EMR Backend (Port 8000)..."
cd emr-backend
uvicorn main:app --reload --port 8000 &
BACKEND_PID=$!
cd ..

# Wait for Backend to be ready before seeding
echo "⏳ Waiting for Backend to initialize..."
sleep 5

# 2. Seed Data
echo "🌱 Seeding Database with Mock Data..."
python3 seed_data.py

# 3. Start Frontend (Patient Portal)
echo "💻 Starting Patient Portal (Port 3000)..."
cd patient-portal
npm install 
npm run dev -- --port 3000 &
FRONTEND_PID=$!
cd ..

# 4. Start Hospital ECG Dashboard
echo "💻 Starting Hospital Portal (Port 5173)..."
cd hospital-portal
npm install
npm run dev -- --host &
HOSPITAL_PID=$!
cd ..

# 5. Start Doctor Dashboard
echo "📊 Starting Doctor's Dashboard (Port 8501)..."
streamlit run doctor-dashboard/app.py --server.headless true &
DASHBOARD_PID=$!

# 6. Start Hardware Gateway
echo "🔌 Starting Hardware Gateway..."
python3 gateway/service.py &
GATEWAY_PID=$!

echo "==================================================="
echo "✅ SYSTEM LIVE!"
echo "   - Backend:   http://localhost:8000"
echo "   - Hospital:  http://localhost:5173"
echo "   - Patient:  http://localhost:3000"
echo "   - Dashboard: http://localhost:8501"
echo "   - Gateway:   Active (Logs in terminal)"
echo ""
echo "⚠️  REMINDER: Make sure Ganache is running on Port 7545!"
echo "==================================================="

# Keep script running to maintain background processes
wait
