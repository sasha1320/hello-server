// hello-server CI/CD pipeline
// Jenkins runs in Kubernetes: every build gets a temporary agent pod (podTemplate, as in the course labs).
// Flow: Checkout -> Install tools -> Lint || Security -> Unit tests -> Build & Push (Kaniko)
//       -> Render Helm chart -> Update the GitOps repo -> Argo CD deploys

def imageRepo  = 'docker.io/per13/hello-server'
def imageTag   = env.BUILD_NUMBER
def gitopsRepo = 'github.com/sasha1320/hello-server-gitops.git'
def department = 'hr'
def appName    = 'hello-server'
def envName    = 'dev'

// Check the repo for new commits every 2 minutes
// (a GitHub webhook cannot reach minikube on my laptop)
properties([pipelineTriggers([pollSCM('H/2 * * * *')])])

podTemplate(
  containers: [
    containerTemplate(name: 'python',   image: 'python:3.12-slim',                             command: 'cat',          ttyEnabled: true),
    containerTemplate(name: 'hadolint', image: 'hadolint/hadolint:latest-debian',              command: 'cat',          ttyEnabled: true),
    containerTemplate(name: 'trivy',    image: 'aquasec/trivy:latest',                         command: 'cat',          ttyEnabled: true),
    containerTemplate(name: 'kaniko',   image: 'gcr.io/kaniko-project/executor:v1.23.2-debug', command: '/busybox/cat', ttyEnabled: true),
    containerTemplate(name: 'helm',     image: 'alpine/helm:3.16.3',                           command: 'cat',          ttyEnabled: true)
  ]
) {
  node(POD_LABEL) {

    stage('Checkout') {
      checkout scm
      sh 'git log -1 --oneline'
    }

    stage('Install tools') {
      container('python') {
        sh 'pip install --quiet --no-cache-dir -r requirements-dev.txt'
      }
    }

    stage('Lint & Security') {
      parallel(
        'Lint': {
          container('python')   { sh 'flake8 app.py tests' }
          container('hadolint') { sh 'hadolint --failure-threshold error Dockerfile' }
        },
        'Security': {
          container('python') { sh 'bandit -r app.py' }
          container('trivy')  { sh 'trivy fs --scanners vuln --severity HIGH,CRITICAL --exit-code 1 --no-progress .' }
        }
      )
    }

    stage('Unit tests') {
      container('python') {
        sh 'python -m pytest -v'
      }
    }

    stage('Build & Push') {
      container('kaniko') {
        // Docker Hub login comes from Jenkins Credentials (ID: dockerhub-credentials),
        // the same place as the GitHub token. Jenkins masks both values in the log.
        withCredentials([usernamePassword(credentialsId: 'dockerhub-credentials',
                                          usernameVariable: 'DH_USER',
                                          passwordVariable: 'DH_TOKEN')]) {
          // Single quotes: the shell reads the variables, Groovy never sees the secret
          sh '''
            mkdir -p /kaniko/.docker
            AUTH=$(printf '%s:%s' "$DH_USER" "$DH_TOKEN" | base64 | tr -d '\n')
            printf '{"auths":{"https://index.docker.io/v1/":{"auth":"%s"}}}' "$AUTH" > /kaniko/.docker/config.json
          '''
        }
        sh """
          /kaniko/executor \\
            --context=dir://${env.WORKSPACE} \\
            --dockerfile=Dockerfile \\
            --build-arg APP_VERSION=${imageTag} \\
            --destination=${imageRepo}:${imageTag} \\
            --destination=${imageRepo}:latest
          rm -f /kaniko/.docker/config.json
        """
      }
    }

    stage('Render Helm chart') {
      // The GitOps repo is public, so cloning needs no password
      sh "rm -rf gitops && git clone --branch main https://${gitopsRepo} gitops"
      container('helm') {
        sh """
          mkdir -p gitops/systems/${department}/${envName}
          helm template ${appName} ./helmchart \\
            --namespace ${department}-${envName} \\
            -f helmchart/values-${envName}.yaml \\
            --set image.tag=${imageTag} \\
            > gitops/systems/${department}/${envName}/${appName}.yaml
        """
      }
    }

    stage('Update GitOps') {
      dir('gitops') {
        withCredentials([usernamePassword(credentialsId: 'github-credentials',
                                          usernameVariable: 'GIT_USER',
                                          passwordVariable: 'GIT_TOKEN')]) {
          sh """
            git config user.name  'Jenkins CI'
            git config user.email 'jenkins@ci.local'
            git add systems/${department}/${envName}/${appName}.yaml
            if git diff --cached --quiet; then
              echo 'GitOps manifest did not change, nothing to push'
            else
              git commit -m 'ci(${envName}): ${appName} image ${imageTag}'
              git push https://\${GIT_USER}:\${GIT_TOKEN}@${gitopsRepo} HEAD:main
            fi
          """
        }
      }
    }
  }
}
