#!/bin/bash

# Exit immediately if a command exits with a non-zero status
set -e

# Configuration
PROJECT_ID=$(gcloud config get-value project)
LOCATION="us-central1"

# Get the directory where this script is located
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
BASE_DIR="$( cd "$SCRIPT_DIR/.." && pwd )"
REPO_NAME="course-creation-ai-agent-architecture"

echo "Deploying to Google Cloud Run"
echo "Project: $PROJECT_ID"
echo "Location: $LOCATION"
echo "Repository: $REPO_NAME"

# Set the project
gcloud config set project "$PROJECT_ID"

# Enable required APIs
echo "Enabling required APIs..."
gcloud services enable run.googleapis.com artifactregistry.googleapis.com cloudbuild.googleapis.com

# Create artifact repository if it doesn't exist
echo "Checking/Creating artifact repository..."
if ! gcloud artifacts repositories describe "$REPO_NAME" \
    --location "$LOCATION" \
    --project "$PROJECT_ID" > /dev/null 2>&1; then
    echo "Creating repository $REPO_NAME..."
    gcloud artifacts repositories create "$REPO_NAME" \
        --repository-format=docker \
        --location "$LOCATION" \
        --description="Docker repository for $REPO_NAME"
    gcloud auth configure-docker $LOCATION-docker.pkg.dev --quiet
fi

# Function to build and deploy the agents (researcher, judge, content_builder)
# the function returns the URL of the deployed agent
deploy_agent() {
    local agent_name="$1"
    local is_orchestrator="$2"
    local result_var_name="$3"
    local agent_dir="$BASE_DIR/$agent_name"
    local image_name="$agent_name-image"

    # sanitize the agent name to be used as a cloud run name
    local cloud_run_name=$(echo -n "$agent_name" | tr '[:upper:]' '[:lower:]' | tr -c '[:alnum:]-' '-')
    
    echo "==================================================">&2
    echo "Deploying $agent_name...">&2
    echo "==================================================">&2
    
    # Check if directory exists
    if [ ! -d "$agent_dir" ]; then
        echo "Error: Directory $agent_dir not found">&2
        return 1
    fi
    
    # Change to agent directory
    cd "$agent_dir"
    
    # Build the Docker image
    echo "Building Docker image: $image_name...">&2
    gcloud builds submit \
        --tag "$LOCATION-docker.pkg.dev/$PROJECT_ID/$REPO_NAME/$image_name:latest" \
        --project "$PROJECT_ID"
    
    # Deploy to Cloud Run
    # sub-agents are deployed without environment variables
    if [ "$is_orchestrator" = false ]; then
        echo "Deploying to Cloud Run: $cloud_run_name...">&2
        gcloud run deploy "$cloud_run_name" \
            --image "$LOCATION-docker.pkg.dev/$PROJECT_ID/$REPO_NAME/$image_name:latest" \
            --region "$LOCATION" \
            --platform "managed" \
        --allow-unauthenticated \
        --project "$PROJECT_ID" \
        --memory 1Gi \
        --timeout 600
    else
        # orchestrator is deployed with environment variables
        echo "Deploying to Cloud Run: $cloud_run_name...">&2
        gcloud run deploy "$cloud_run_name" \
            --image "$LOCATION-docker.pkg.dev/$PROJECT_ID/$REPO_NAME/$image_name:latest" \
            --region "$LOCATION" \
            --platform "managed" \
            --allow-unauthenticated \
            --project "$PROJECT_ID" \
            --memory 1Gi \
            --timeout 600 \
            --set-env-vars RESEARCHER_AGENT_CARD_URL="$researcher_url/.well-known/agent-card.json" \
            --set-env-vars JUDGE_AGENT_CARD_URL="$judge_url/.well-known/agent-card.json" \
            --set-env-vars CONTENT_BUILDER_AGENT_CARD_URL="$content_builder_url/.well-known/agent-card.json"
    fi  
    
    # Get the URL
    local url=$(gcloud run services describe "$cloud_run_name" \
        --region "$LOCATION" \
        --platform "managed" \
        --format 'value(status.url)')

    # Update the service
    gcloud run services update $cloud_run_name \
       --region $LOCATION \
       --update-env-vars APP_URL=$url \
       --update-env-vars GOOGLE_CLOUD_PROJECT=$PROJECT_ID \
       --update-env-vars GOOGLE_CLOUD_LOCATION=$LOCATION \
       --update-env-vars GOOGLE_GENAI_USE_VERTEXAI=True
    
    if [ -n "$result_var_name" ]; then
        printf -v "$result_var_name" "%s" "$url"
    fi
    
    echo "Successfully deployed $agent_name" >&2
    
    # Return to base directory
    cd "$BASE_DIR"
}

# Deploy all agents
deploy_agent "researcher" false "researcher_url"
deploy_agent "judge" false "judge_url"
deploy_agent "content_builder" false "content_builder_url"

echo "=================================================="
echo "All sub-agents deployed successfully!"
echo "=================================================="

# Output final URLs for researcher, judge, and content_builder agents
echo "Researcher: $researcher_url"
echo "Judge: $judge_url/.well-known/agent-card.json"
echo "Content Builder: $content_builder_url/.well-known/agent-card.json"

# Now the orchestrator
echo "=================================================="
echo "Deploying orchestrator..."
echo "=================================================="

deploy_agent "orchestrator" true "orchestrator_url"

echo "orchestrator deployed successfully!"
echo "URL: $orchestrator_url"
echo "Agent Card: $orchestrator_url/.well-known/agent-card.json"