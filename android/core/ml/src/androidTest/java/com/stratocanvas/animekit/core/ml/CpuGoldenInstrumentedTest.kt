package com.stratocanvas.animekit.core.ml

import android.graphics.BitmapFactory
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.security.MessageDigest
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class CpuGoldenInstrumentedTest {
    @Test
    fun defaultBackendPreparationCompletes() = runBlocking {
        val targetContext = InstrumentationRegistry.getInstrumentation().targetContext
        val engine = AndroidInferenceEngine(targetContext)

        engine.prepare()

        assertTrue(engine.backendStatus.value is InferenceBackendStatus.Ready)
    }

    @Test
    fun cpuFeatureBackendMatchesPinnedProbe() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val targetContext = instrumentation.targetContext
        val probe = instrumentation.context.assets.open("cpu-feature-probe.json").bufferedReader().use {
            JSONObject(it.readText())
        }
        val spec = modelSpec(InferenceModel.Feature)
        assertEquals(spec.sha256, probe.getJSONObject("model").getString("sha256"))
        val input = probe.getJSONObject("input")
        val shape = input.getJSONArray("shape").toLongArray()
        val pattern = input.getJSONArray("repeatingPattern").toFloatArray()
        val valueCount = shape.fold(1L, Long::times).toInt()
        val tensor = FloatArray(valueCount) { pattern[it % pattern.size] }
        val modelFile = AndroidModelAssetStore(targetContext).prepareModels().getValue(InferenceModel.Feature)
        val output = OrtInferenceBackendFactory().create(
            InferenceModel.Feature,
            modelFile,
            InferenceBackend.Cpu,
        ).use { session ->
            session.run(tensor, shape, spec.inputName, spec.outputName)
        }
        val expectedEmbedding = probe.getJSONArray("embedding").toFloatArray()

        assertTrue(
            "Feature CPU backend diverged from the identical pinned input tensor",
            cosineSimilarity(expectedEmbedding, output.values) >= 0.999f,
        )
    }

    @Test
    fun cpuPipelineMatchesPinnedDecisions() = runBlocking {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val testAssets = instrumentation.context.assets
        val targetContext = instrumentation.targetContext
        val golden = testAssets.open("cpu-reference.json").bufferedReader().use {
            JSONObject(it.readText())
        }
        val fixtureBytes = testAssets.open("fixtures/anime_three_heads.png").use { it.readBytes() }
        assertEquals(
            golden.getJSONObject("fixture").getString("sha256"),
            fixtureBytes.sha256(),
        )
        val bitmap = BitmapFactory.decodeByteArray(fixtureBytes, 0, fixtureBytes.size)
            ?: error("Could not decode CPU golden fixture")
        val engine = AndroidInferenceEngine(
            modelAssetStore = AndroidModelAssetStore(targetContext),
            backendFactory = OrtInferenceBackendFactory(),
            backendPreference = BackendPreference.CpuOnly,
        )

        engine.prepare()
        val actualDetections = engine.detectHeads(bitmap)
        val expectedDetections = golden.getJSONArray("detections")
        assertEquals(expectedDetections.length(), actualDetections.size)

        val actualEmbeddings = actualDetections.mapIndexed { index, detection ->
            val expected = expectedDetections.getJSONObject(index)
            assertEquals(
                expected.getDouble("confidence") >= MlContract.DETECTOR_CONFIDENCE,
                detection.confidence >= MlContract.DETECTOR_CONFIDENCE,
            )
            assertBoxClose(expected, detection.box)
            val embedding = engine.extractEmbedding(bitmap, detection.box)
            val expectedEmbedding = expected.getJSONArray("embedding").toFloatArray()
            val similarity = cosineSimilarity(expectedEmbedding, embedding)
            assertTrue(
                "Fixture embedding $index cosine similarity $similarity was below 0.999",
                similarity >= 0.999f,
            )
            embedding
        }

        val distances = engine.pairwiseDistances(actualEmbeddings)
        val expectedDecisions = golden.getJSONArray("ccipThresholdDecisions")
        for (row in 0 until distances.dimension) {
            val expectedRow = expectedDecisions.getJSONArray(row)
            for (column in 0 until distances.dimension) {
                assertEquals(
                    expectedRow.getBoolean(column),
                    distances[row, column] <= MlContract.CCIP_THRESHOLD,
                )
            }
        }

        val actualMembership = OpticsXiClusterer().cluster(
            actualEmbeddings.indices.map { index -> ClusterHead(index.toString(), actualEmbeddings[index]) },
            distances,
        ).map { cluster -> cluster.headIds.map(String::toInt) }
        val expectedMembership = golden.getJSONArray("clusterMembership").toIntLists()
        assertEquals(expectedMembership, actualMembership)
        bitmap.recycle()
    }

    private fun assertBoxClose(expected: JSONObject, actual: NormalizedBox) {
        val tolerance = 0.01
        assertEquals(expected.getDouble("minX"), actual.minX.toDouble(), tolerance)
        assertEquals(expected.getDouble("minY"), actual.minY.toDouble(), tolerance)
        assertEquals(expected.getDouble("maxX"), actual.maxX.toDouble(), tolerance)
        assertEquals(expected.getDouble("maxY"), actual.maxY.toDouble(), tolerance)
    }

    private fun JSONArray.toFloatArray(): FloatArray = FloatArray(length()) { getDouble(it).toFloat() }

    private fun JSONArray.toLongArray(): LongArray = LongArray(length()) { getLong(it) }

    private fun JSONArray.toIntLists(): List<List<Int>> = List(length()) { index ->
        val row = getJSONArray(index)
        List(row.length()) { column -> row.getInt(column) }
    }

    private fun ByteArray.sha256(): String = MessageDigest.getInstance("SHA-256")
        .digest(this)
        .joinToString("") { "%02x".format(it) }

    private fun cosineSimilarity(lhs: FloatArray, rhs: FloatArray): Float {
        require(lhs.size == rhs.size)
        var dot = 0.0
        var lhsSquares = 0.0
        var rhsSquares = 0.0
        for (index in lhs.indices) {
            dot += lhs[index].toDouble() * rhs[index]
            lhsSquares += lhs[index].toDouble() * lhs[index]
            rhsSquares += rhs[index].toDouble() * rhs[index]
        }
        return (dot / kotlin.math.sqrt(lhsSquares * rhsSquares)).toFloat()
    }
}
