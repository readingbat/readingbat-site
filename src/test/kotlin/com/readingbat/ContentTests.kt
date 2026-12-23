/*
 *   Copyright © 2026 Paul Ambrose
 *
 *   Licensed under the Apache License, Version 2.0 (the "License");
 *   you may not use this file except in compliance with the License.
 *   You may obtain a copy of the License at
 *
 *         http://www.apache.org/licenses/LICENSE-2.0
 *
 *   Unless required by applicable law or agreed to in writing, software
 *   distributed under the License is distributed on an "AS IS" BASIS,
 *   WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 *   See the License for the specific language governing permissions and
 *   limitations under the License.
 */
package com.readingbat

import com.readingbat.common.KtorProperty
import com.readingbat.common.Property
import com.readingbat.dsl.ChallengeGroup
import com.readingbat.kotest.TestSupport.answerAllWith
import com.readingbat.kotest.TestSupport.answerAllWithCorrectAnswer
import com.readingbat.kotest.TestSupport.forEachAnswer
import com.readingbat.kotest.TestSupport.forEachChallenge
import com.readingbat.kotest.TestSupport.forEachGroup
import com.readingbat.kotest.TestSupport.forEachLanguage
import com.readingbat.kotest.TestSupport.shouldHaveAnswer
import com.readingbat.kotest.TestSupport.testModule
import com.readingbat.posts.AnswerStatus
import content
import io.kotest.assertions.assertSoftly
import io.kotest.assertions.withClue
import io.kotest.core.spec.style.StringSpec
import io.kotest.core.test.config.TestConfig
import io.kotest.matchers.ints.shouldBeGreaterThanOrEqual
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldBeBlank
import io.ktor.server.testing.runTestApplication
import kotlinx.coroutines.runBlocking
import kotlin.time.Duration.Companion.minutes

class ContentTests : StringSpec() {
  init {
    beforeTest {
      Property.IS_PRODUCTION.setProperty("true")
      Property.IS_TESTING.setProperty("false")
      KtorProperty.assignInitialized()
    }

    // readingbat-core logs a content repo it can't read and carries on without it, so the tests below would pass with
    // nothing to check. Each include in Content.kt has its own minimum, well under its real count, so that ordinary
    // edits to a content repo don't fail the build.
    "Every content repo is loaded" {
      val (athenian, python) = content.python.challengeGroups.partition { it.groupName.value.startsWith("Athenian: ") }

      assertSoftly {
        content.java.challengeGroups.shouldHaveAtLeast(100, "Java", "readingbat/readingbat-java-content")
        content.kotlin.challengeGroups.shouldHaveAtLeast(50, "Kotlin", "readingbat/readingbat-java-content")
        python.shouldHaveAtLeast(100, "Python", "readingbat/readingbat-python-content")
        athenian.shouldHaveAtLeast(50, "Python", "maleich/ReadingBat-content")
      }
    }

    // testApplication stops its body after 60 seconds, too short for this many challenges, and a Kotest timeout can't
    // raise that limit. runTestApplication has no limit of its own, so SWEEP_TIMEOUT is the one that applies.
    "Test all challenges".config(TestConfig(timeout = SWEEP_TIMEOUT)) {
      runTestApplication {
        application { testModule(content) }

        content.forEachLanguage {
          forEachGroup {
            forEachChallenge {
              answerAllWith(this@runTestApplication, "") {
                answerStatus shouldBe AnswerStatus.NOT_ANSWERED
                hint.shouldBeBlank()
              }

              answerAllWith(this@runTestApplication, "wrong answer") {
                answerStatus shouldBe AnswerStatus.INCORRECT
              }

              answerAllWithCorrectAnswer(this@runTestApplication) {
                answerStatus shouldBe AnswerStatus.CORRECT
                hint.shouldBeBlank()
              }
            }
          }
        }
      }
    }

    "Test with correct answers".config(TestConfig(timeout = SWEEP_TIMEOUT)) {
      runTestApplication {
        application { testModule(content) }
        content.forEachLanguage {
          forEachGroup {
            forEachChallenge {
              forEachAnswer {
                runBlocking { it shouldHaveAnswer correctAnswers()[it.index] }
              }
            }
          }
        }
      }
    }
  }

  private fun List<ChallengeGroup<*>>.shouldHaveAtLeast(minimum: Int, language: String, repo: String) {
    val count = sumOf { it.challenges.size }
    withClue(
      "Expected at least $minimum $language challenges from https://github.com/$repo but found $count. The repo " +
        "probably couldn't be read: check that GITHUB_OAUTH is set to a valid GitHub token that has API calls left " +
        "this hour. The test report's output has the cause, after \"While evaluating content source\".",
    ) {
      count shouldBeGreaterThanOrEqual minimum
    }
  }

  private companion object {
    // The sweep takes under two minutes locally, and CI runs several times slower.
    val SWEEP_TIMEOUT = 10.minutes
  }
}
