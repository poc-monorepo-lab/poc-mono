// Jenkins (PoC): comprobación de manifiestos en PRs → estado `jenkins/locks` en GitHub.
pipeline {
  agent any
  options { timestamps(); disableConcurrentBuilds(); buildDiscarder(logRotator(numToKeepStr: '10')) }
  environment {
    MODULES_REPO = ''   // vacío en el modelo A (módulos en el mismo repo)
  }
  stages {
    stage('locks') {
      when { changeRequest() }
      steps {
        withCredentials([usernamePassword(credentialsId: 'github-app', usernameVariable: 'GH_APP', passwordVariable: 'GH_TOKEN')]) {
          sh 'pwsh -NoProfile -File .jenkins/locks.ps1'
        }
      }
    }
  }
}
