pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "AnimeKit"
include(":app")
include(":core:analysis")
include(":core:database")
include(":core:designsystem")
include(":core:domain")
include(":core:media")
include(":core:ml")
include(":core:testing")
include(":feature:albums")
include(":feature:analysis")
include(":feature:duplicates")
include(":feature:review")
include(":feature:settings")
include(":feature:viewer")

