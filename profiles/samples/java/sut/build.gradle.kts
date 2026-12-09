plugins {
    java
    jacoco
    checkstyle
    id("info.solidsoft.pitest") version "1.19.0"
}

repositories {
    mavenCentral()
}

java {
    toolchain {
        languageVersion = JavaLanguageVersion.of(21)
    }
}

dependencies {
    testImplementation(platform("org.junit:junit-bom:6.1.3"))
    testImplementation("org.junit.jupiter:junit-jupiter")
    testRuntimeOnly("org.junit.platform:junit-platform-launcher")
    testImplementation("org.jetbrains:jetCheck:0.3.0")
    testImplementation("io.vavr:vavr-test:1.0.0")
    testImplementation("org.mockito:mockito-core:5.24.0")
    testImplementation("io.rest-assured:rest-assured:6.3.0")
    testImplementation(platform("org.testcontainers:testcontainers-bom:2.0.5"))
    testImplementation("org.testcontainers:testcontainers-postgresql")
    testImplementation("org.testcontainers:testcontainers-junit-jupiter")
    testImplementation("org.postgresql:postgresql:42.7.15")
}

tasks.withType<JavaCompile>().configureEach {
    options.compilerArgs.add("-parameters")
}

tasks.test {
    useJUnitPlatform()
}

jacoco {
    toolVersion = "0.8.16"
}

tasks.jacocoTestReport {
    reports {
        xml.required = true
        csv.required = true
    }
}

pitest {
    pitestVersion = "1.30.2"
    junit5PluginVersion = "1.2.3"
    targetClasses = setOf("tally.*")
    targetTests = setOf("tally.unit.*", "tally.component.*")
    excludedTestClasses = setOf("tally.component.LedgerContainerTest")
    threads = 2
    timestampedReports = false
}
