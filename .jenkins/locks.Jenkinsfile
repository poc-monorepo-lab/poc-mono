// Jenkins (PoC): checks de PR → estados `jenkins/locks` (manifiestos) y `jenkins/contrato` (argumentos XAML de módulos, P29) en GitHub.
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
          catchError(buildResult: 'FAILURE', stageResult: 'FAILURE') { sh 'pwsh -NoProfile -File .jenkins/locks.ps1' }
        }
      }
    }
    stage('contrato') {
      // Solo donde viven los módulos (modelo A). En el modelo B iría en el repo de módulos.
      when { allOf { changeRequest(); environment name: 'MODULES_REPO', value: '' } }
      steps {
        withCredentials([usernamePassword(credentialsId: 'github-app', usernameVariable: 'GH_APP', passwordVariable: 'GH_TOKEN')]) {
          catchError(buildResult: 'FAILURE', stageResult: 'FAILURE') { sh 'pwsh -NoProfile -File .jenkins/contract.ps1' }
        }
      }
    }
  }
}
