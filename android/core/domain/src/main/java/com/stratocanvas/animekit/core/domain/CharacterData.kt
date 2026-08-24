@file:OptIn(ExperimentalSerializationApi::class)

package com.stratocanvas.animekit.core.domain

import java.text.Normalizer
import java.nio.ByteBuffer
import java.nio.charset.CodingErrorAction
import java.util.Locale
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.floatOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray

object CharacterDataArchiveContract {
    const val TYPE_IDENTIFIER = "com.stratocanvas.animekit.character-data"
    const val FORMAT_VERSION = 1
    const val FILENAME_EXTENSION = "animecharacters"
    const val MIME_TYPE = "application/vnd.stratocanvas.animekit.character-data+json"
    const val EMBEDDING_DIMENSIONS = 768
    val IMPORT_MIME_TYPES = arrayOf(
        MIME_TYPE,
        "application/json",
        "application/octet-stream",
    )
}

data class PortableCharacter(
    val name: String,
    val mergedEmbedding: List<Float>,
)

enum class CharacterDataImportMode {
    Merge,
    Replace,
}

sealed interface CharacterDataOperationResult {
    data object Success : CharacterDataOperationResult
    data class Exported(val bytes: ByteArray, val fileName: String) : CharacterDataOperationResult
    data class SuccessWithReviewRefreshFailure(val message: String) : CharacterDataOperationResult
    data object Busy : CharacterDataOperationResult
    data class ArchiveFailure(val error: CharacterDataArchiveException) : CharacterDataOperationResult
    data class FileFailure(val message: String) : CharacterDataOperationResult
    data class DatabaseFailure(val message: String) : CharacterDataOperationResult
}

sealed class CharacterDataArchiveException(message: String) : Exception(message) {
    data object InvalidFile : CharacterDataArchiveException("올바른 캐릭터 데이터 파일이 아닙니다.")
    data object InvalidTypeIdentifier : CharacterDataArchiveException("AnimeKit 캐릭터 데이터 파일이 아닙니다.")
    data object UnsupportedFormatVersion : CharacterDataArchiveException("지원하지 않는 캐릭터 데이터 파일입니다.")
    data object IncompatibleEmbeddingModel :
        CharacterDataArchiveException("현재 버전과 호환되지 않는 캐릭터 식별 정보입니다.")
    data object EmptyCharacterName : CharacterDataArchiveException("이름이 없는 캐릭터가 포함되어 있습니다.")
    data class DuplicateCharacterName(val name: String) :
        CharacterDataArchiveException("중복된 캐릭터 이름이 포함되어 있습니다: $name")
    data class InvalidEmbeddingDimension(val name: String, val count: Int) :
        CharacterDataArchiveException("${name}의 캐릭터 식별 정보 크기가 올바르지 않습니다: $count")
    data class InvalidEmbeddingValue(val name: String) :
        CharacterDataArchiveException("${name}의 캐릭터 식별 정보가 올바르지 않습니다.")
    data class InvalidExportEmbedding(val name: String) :
        CharacterDataArchiveException("${name}의 캐릭터 식별 정보가 올바르지 않습니다.")
}

interface CharacterDataRepository {
    suspend fun exportPortableCharacters(): List<PortableCharacter>

    suspend fun importPortableCharacters(
        characters: List<PortableCharacter>,
        mode: CharacterDataImportMode,
        timestampMillis: Long,
    )

    suspend fun resetInternalLibrary(cursor: SyncCursor)
}

fun interface LibraryResetHost {
    suspend fun resetWithNewBaseline(reset: suspend (SyncCursor) -> Unit)
}

fun interface AnalysisWorkQueue {
    suspend fun cancelQueuedWorkAndWait()
}

interface CharacterDataOperations {
    val isBusy: StateFlow<Boolean>

    suspend fun exportArchive(): CharacterDataOperationResult

    suspend fun importArchive(
        characters: List<PortableCharacter>,
        mode: CharacterDataImportMode,
    ): CharacterDataOperationResult

    suspend fun resetInternalLibrary(): CharacterDataOperationResult
}

class ExclusiveOperationLock {
    private val mutex = Mutex()
    private val held = MutableStateFlow(false)
    val isHeld: StateFlow<Boolean> = held.asStateFlow()

    suspend fun <T> withLock(block: suspend () -> T): T = mutex.withLock {
        held.value = true
        try {
            block()
        } finally {
            held.value = false
        }
    }

    suspend fun <T> tryWithLock(block: suspend () -> T): T? {
        if (!mutex.tryLock()) return null
        held.value = true
        return try {
            block()
        } finally {
            held.value = false
            mutex.unlock()
        }
    }
}

object CharacterDataArchiveCodec {
    private val json = Json {
        ignoreUnknownKeys = true
        prettyPrint = true
        prettyPrintIndent = "  "
        encodeDefaults = true
        isLenient = false
        coerceInputValues = false
    }

    fun decode(bytes: ByteArray, expectedEmbeddingModelVersion: String): List<PortableCharacter> {
        val root = try {
            val text = Charsets.UTF_8
                .newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(ByteBuffer.wrap(bytes))
                .toString()
            json.parseToJsonElement(text).jsonObject
        } catch (_: Exception) {
            throw CharacterDataArchiveException.InvalidFile
        }
        return charactersFrom(root, expectedEmbeddingModelVersion)
    }

    fun encode(
        characters: List<PortableCharacter>,
        embeddingModelVersion: String,
    ): ByteArray {
        val validated = validateCharacters(characters)
        val document = buildJsonObject {
            put("typeIdentifier", CharacterDataArchiveContract.TYPE_IDENTIFIER)
            put("formatVersion", CharacterDataArchiveContract.FORMAT_VERSION)
            put("embeddingModelVersion", embeddingModelVersion)
            putJsonArray("characters") {
                validated.forEach { character ->
                    add(
                        buildJsonObject {
                            put("name", character.name)
                            put(
                                "mergedEmbedding",
                                JsonArray(character.mergedEmbedding.map(::JsonPrimitive)),
                            )
                        },
                    )
                }
            }
        }
        return json.encodeToString(JsonObject.serializer(), document).toByteArray(Charsets.UTF_8)
    }

    private fun charactersFrom(
        root: JsonObject,
        expectedEmbeddingModelVersion: String,
    ): List<PortableCharacter> {
        val typeIdentifier = root.requiredString("typeIdentifier")
        if (typeIdentifier != CharacterDataArchiveContract.TYPE_IDENTIFIER) {
            throw CharacterDataArchiveException.InvalidTypeIdentifier
        }
        val formatVersion = root.requiredInt("formatVersion")
        if (formatVersion != CharacterDataArchiveContract.FORMAT_VERSION) {
            throw CharacterDataArchiveException.UnsupportedFormatVersion
        }
        val embeddingModelVersion = root.requiredString("embeddingModelVersion")
        if (embeddingModelVersion != expectedEmbeddingModelVersion) {
            throw CharacterDataArchiveException.IncompatibleEmbeddingModel
        }
        val charactersElement = root["characters"] ?: throw CharacterDataArchiveException.InvalidFile
        return validateCharacters(
            charactersElement.objectArray().map { character ->
                PortableCharacter(
                    name = character.requiredString("name"),
                    mergedEmbedding = character.requiredFloatArray("mergedEmbedding"),
                )
            },
        )
    }

    private fun validateCharacters(characters: List<PortableCharacter>): List<PortableCharacter> {
        val seenKeys = mutableSetOf<String>()
        return characters.map { character ->
            val name = character.name.trim()
            if (name.isEmpty()) throw CharacterDataArchiveException.EmptyCharacterName
            val key = name.normalizedCharacterName()
            if (!seenKeys.add(key)) throw CharacterDataArchiveException.DuplicateCharacterName(name)
            val embedding = character.mergedEmbedding
            if (embedding.size != CharacterDataArchiveContract.EMBEDDING_DIMENSIONS) {
                throw CharacterDataArchiveException.InvalidEmbeddingDimension(name, embedding.size)
            }
            if (embedding.any { value -> !value.isFinite() }) {
                throw CharacterDataArchiveException.InvalidEmbeddingValue(name)
            }
            PortableCharacter(name = name, mergedEmbedding = embedding)
        }
    }

    private fun JsonObject.requiredString(key: String): String {
        val primitive = this[key]?.asPrimitive() ?: throw CharacterDataArchiveException.InvalidFile
        if (!primitive.isString) throw CharacterDataArchiveException.InvalidFile
        return primitive.contentOrNull ?: throw CharacterDataArchiveException.InvalidFile
    }

    private fun JsonObject.requiredInt(key: String): Int {
        val primitive = this[key]?.asPrimitive() ?: throw CharacterDataArchiveException.InvalidFile
        if (primitive.isString || primitive.booleanOrNull != null) {
            throw CharacterDataArchiveException.InvalidFile
        }
        return primitive.intOrNull ?: throw CharacterDataArchiveException.InvalidFile
    }

    private fun JsonObject.requiredFloatArray(key: String): List<Float> {
        val array = try {
            this[key]?.jsonArray ?: throw CharacterDataArchiveException.InvalidFile
        } catch (error: CharacterDataArchiveException) {
            throw error
        } catch (_: Exception) {
            throw CharacterDataArchiveException.InvalidFile
        }
        return array.map { element ->
            val primitive = element.asPrimitive()
            if (primitive.isString || primitive.booleanOrNull != null) {
                throw CharacterDataArchiveException.InvalidFile
            }
            primitive.floatOrNull ?: throw CharacterDataArchiveException.InvalidFile
        }
    }

    private fun JsonElement.asPrimitive(): JsonPrimitive = try {
        jsonPrimitive
    } catch (_: Exception) {
        throw CharacterDataArchiveException.InvalidFile
    }

    private fun JsonElement.objectArray(): List<JsonObject> {
        val array = try {
            jsonArray
        } catch (_: Exception) {
            throw CharacterDataArchiveException.InvalidFile
        }
        return array.map { element ->
            try {
                element.jsonObject
            } catch (_: Exception) {
                throw CharacterDataArchiveException.InvalidFile
            }
        }
    }
}

fun String.normalizedCharacterName(): String = Normalizer
    .normalize(trim(), Normalizer.Form.NFD)
    .replace(COMBINING_MARKS, "")
    .lowercase(Locale.ROOT)

private val COMBINING_MARKS = "\\p{M}+".toRegex()
