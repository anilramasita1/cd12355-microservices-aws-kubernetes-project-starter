# Use Python 3.10 to match the application runtime
FROM python:3.10-slim

# Prevent Python from creating unnecessary cache files
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

# Set the working directory inside the container
WORKDIR /app

# Install Python dependencies
COPY analytics/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Copy application source code
COPY analytics/ .

# Run the application as a non-root user
RUN useradd --create-home appuser && chown -R appuser:appuser /app
USER appuser

# Flask application port
EXPOSE 5153

# Start the application
CMD ["python", "app.py"]
