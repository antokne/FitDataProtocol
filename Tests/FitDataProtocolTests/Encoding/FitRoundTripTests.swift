//
//  FitRoundTripTests.swift
//  FitDataProtocolTests
//
//  Created by Antony Gardiner on 28/11/26.
//

import XCTest
@testable import FitDataProtocol

/// Tests that decoded messages encode back to the same values.
///
/// The tests make small FIT files byte by byte, so they control the byte order of each message.
/// Wahoo ELEMNT devices write all messages big-endian.
final class FitRoundTripTests: XCTestCase {

	// MARK: - Big-endian messages

	func testBigEndianRecordKeepsValuesAfterRoundTrip() throws {
		let file = FitTestFileBuilder()
			.record(architecture: .big, timestamp: 1_164_685_037, distanceCm: 1_863_169, power: 180)
			.build()

		let decoded = try decode(file)
		let record = try XCTUnwrap(decoded.messages.first as? RecordMessage)
		XCTAssertEqual(record.architecture, .big)
		assertRecord(record, distanceM: 18_631.69, power: 180)

		let reDecoded = try decode(try encode(decoded.messages))
		let reRecord = try XCTUnwrap(reDecoded.messages.first as? RecordMessage)
		XCTAssertEqual(reRecord.architecture, .big)
		assertRecord(reRecord, distanceM: 18_631.69, power: 180)
	}

	func testDefinitionEncodesGlobalNumberInItsArchitecture() {
		let definition = DefinitionMessage(architecture: .big,
										   globalMessageNumber: 65_280,
										   fields: 0,
										   fieldDefinitions: [],
										   developerFieldDefinitions: [])
		let data = definition.encode()
		// reserved, architecture, global message number (2 bytes), field count
		XCTAssertEqual(Array(data), [0x00, 0x01, 0xFF, 0x00, 0x00])

		let little = definition.with(architecture: .little).encode()
		XCTAssertEqual(Array(little), [0x00, 0x00, 0x00, 0xFF, 0x00])
	}

	func testRawFieldAccessReadsBigEndianValues() throws {
		let file = FitTestFileBuilder()
			.record(architecture: .big, timestamp: 1_164_685_037, distanceCm: 1_863_169, power: 180,
					developerField: (dataIndex: 0, fieldNumber: 4, value: 42))
			.build()

		let record = try XCTUnwrap(try decode(file).messages.first as? RecordMessage)
		XCTAssertEqual(record.byteOrder, .big)
		XCTAssertEqual(record.globalNumber, 20)
		XCTAssertEqual(record.fieldNumbers, [5, 7, 253])
		XCTAssertEqual(record.rawNumericValue(for: 5), 1_863_169)
		XCTAssertEqual(record.rawNumericValue(for: 7), 180)
		XCTAssertEqual(record.rawNumericValue(for: 253), 1_164_685_037)
		XCTAssertNil(record.rawNumericValue(for: 99))
		let key = FitMessageDeveloperFieldKey(dataIndex: 0, fieldNumber: 4)
		XCTAssertEqual(record.developerFieldKeys, [key])
		XCTAssertEqual(record.rawDeveloperData(for: key), Data([42]))
	}

	func testUnknownMessageReportsSourceGlobalNumber() throws {
		let file = FitTestFileBuilder()
			.unknown(architecture: .big, messageNumber: 65_285, fields: [(0, [0x01])])
			.build()
		let message = try XCTUnwrap(try decode(file, keepsUnknownMessages: true).messages.first)
		XCTAssertEqual(message.globalNumber, 65_285)
	}

	// MARK: - Unknown messages

	func testUnknownMessagesAreIgnoredByDefault() throws {
		let file = FitTestFileBuilder()
			.unknown(architecture: .big, messageNumber: 65_285, fields: [(0, [0x01, 0x02]), (1, [0x03])])
			.build()

		let decoded = try decode(file)
		XCTAssertTrue(decoded.messages.isEmpty)
	}

	func testUnknownMessageKeepsRawBytesAfterRoundTrip() throws {
		let file = FitTestFileBuilder()
			.unknown(architecture: .big, messageNumber: 65_285, fields: [(0, [0x01, 0x02]), (1, [0x03])])
			.build()

		let decoded = try decode(file, keepsUnknownMessages: true)
		let message = try XCTUnwrap(decoded.messages.first as? UnknownMessage)
		XCTAssertEqual(message.messageNumber, 65_285)
		XCTAssertEqual(message.architecture, .big)
		XCTAssertEqual(message.fieldNumbers, [0, 1])
		XCTAssertEqual(message.rawData(for: 0), Data([0x01, 0x02]))
		XCTAssertEqual(message.rawData(for: 1), Data([0x03]))

		let reDecoded = try decode(try encode(decoded.messages), keepsUnknownMessages: true)
		let reMessage = try XCTUnwrap(reDecoded.messages.first as? UnknownMessage)
		XCTAssertEqual(reMessage.messageNumber, 65_285)
		XCTAssertEqual(reMessage.architecture, .big)
		XCTAssertEqual(reMessage.rawData(for: 0), Data([0x01, 0x02]))
		XCTAssertEqual(reMessage.rawData(for: 1), Data([0x03]))
	}

	// MARK: - Paused records

	func testPausedMessageKeepsTypeAfterRoundTrip() throws {
		let file = FitTestFileBuilder()
			.record(architecture: .big, messageNumber: 65_280, timestamp: 1_164_687_533, distanceCm: 1_863_169, power: 180)
			.build()

		let decoded = try decode(file)
		let paused = try XCTUnwrap(decoded.messages.first as? PausedMessage)
		assertRecord(paused, distanceM: 18_631.69, power: 180)

		let reDecoded = try decode(try encode(decoded.messages))
		let rePaused = try XCTUnwrap(reDecoded.messages.first as? PausedMessage)
		assertRecord(rePaused, distanceM: 18_631.69, power: 180)
	}

	func testRecordConvertingPausedMessageKeepsAllFields() throws {
		let file = FitTestFileBuilder()
			.developerDataId(dataIndex: 0)
			.fieldDescription(dataIndex: 0, fieldNumber: 4, name: "Grit")
			.record(architecture: .big, messageNumber: 65_280, timestamp: 1_164_687_533, distanceCm: 1_863_169, power: 180,
					developerField: (dataIndex: 0, fieldNumber: 4, value: 42))
			.build()

		let decoded = try decode(file)
		let paused = try XCTUnwrap(decoded.messages.compactMap { $0 as? PausedMessage }.first)

		let record = RecordMessage(converting: paused)
		XCTAssertTrue(type(of: record) == RecordMessage.self)
		XCTAssertEqual(record.architecture, .big)
		assertRecord(record, distanceM: 18_631.69, power: 180)
		XCTAssertEqual(record.developerData?.first?.data, Data([42]))

		let messages = decoded.messages.map { $0 is PausedMessage ? record : $0 }
		let reDecoded = try decode(try encode(messages, fieldDescriptions: decoded.fieldDescriptions))
		let reRecord = try XCTUnwrap(reDecoded.messages.compactMap { $0 as? RecordMessage }.first)
		XCTAssertTrue(type(of: reRecord) == RecordMessage.self)
		assertRecord(reRecord, distanceM: 18_631.69, power: 180)
		XCTAssertEqual(reRecord.developerData?.first?.data, Data([42]))
	}

	// MARK: - Distance setter

	func testSetDistanceOnBigEndianRecord() throws {
		let file = FitTestFileBuilder()
			.record(architecture: .big, timestamp: 1_164_685_037, distanceCm: 1_863_169, power: 180)
			.build()

		let decoded = try decode(file)
		let record = try XCTUnwrap(decoded.messages.first as? RecordMessage)

		record.setDistance(Measurement(value: 19_000.25, unit: UnitLength.meters))
		assertRecord(record, distanceM: 19_000.25, power: 180)

		let reDecoded = try decode(try encode(decoded.messages))
		let reRecord = try XCTUnwrap(reDecoded.messages.first as? RecordMessage)
		assertRecord(reRecord, distanceM: 19_000.25, power: 180)
	}

	func testSetDistanceNilRemovesField() throws {
		let record = RecordMessage(distance: Measurement(value: 10, unit: UnitLength.meters))
		record.setDistance(nil)
		XCTAssertNil(record.distance)
		XCTAssertNil(record.fieldDataDict[5])
	}

	// MARK: - Developer data

	func testDecoderExposesFieldDescriptions() throws {
		let file = FitTestFileBuilder()
			.developerDataId(dataIndex: 0)
			.fieldDescription(dataIndex: 0, fieldNumber: 4, name: "Grit")
			.build()

		let decoded = try decode(file)
		XCTAssertEqual(decoded.fieldDescriptions.count, 1)
		XCTAssertEqual(decoded.fieldDescriptions.first?.definitionNumber, 4)
		XCTAssertEqual(decoded.fieldDescriptions.first?.fieldName, "Grit")
	}

	func testDeveloperDataKeptAfterRoundTrip() throws {
		let file = FitTestFileBuilder()
			.developerDataId(dataIndex: 0)
			.fieldDescription(dataIndex: 0, fieldNumber: 4, name: "Grit")
			.record(architecture: .big, timestamp: 1_164_685_037, distanceCm: 100, power: 200,
					developerField: (dataIndex: 0, fieldNumber: 4, value: 42))
			.build()

		let decoded = try decode(file)
		let record = try XCTUnwrap(decoded.messages.compactMap { $0 as? RecordMessage }.first)
		XCTAssertEqual(record.devFieldDefinitions.count, 1)
		XCTAssertEqual(record.developerData?.first?.data, Data([42]))

		let reDecoded = try decode(try encode(decoded.messages, fieldDescriptions: decoded.fieldDescriptions))
		let reRecord = try XCTUnwrap(reDecoded.messages.compactMap { $0 as? RecordMessage }.first)
		XCTAssertEqual(reRecord.devFieldDefinitions.count, 1)
		XCTAssertEqual(reRecord.developerData?.first?.data, Data([42]))
		assertRecord(reRecord, distanceM: 1, power: 200)
	}

	func testEncodeDeveloperDataFillsMissingDataWithInvalidBytes() {
		let record = RecordMessage()
		record.devFieldDefinitions = [DeveloperFieldDefinition(fieldNumber: 4, size: 2, dataIndex: 0)]
		XCTAssertEqual(record.encodeDeveloperData(), Data([0xFF, 0xFF]))
	}

	// MARK: - Copy fields

	func testCopyFieldsConvertsByteOrderAndSkipsExcludedFields() throws {
		let file = FitTestFileBuilder()
			.lap(architecture: .big, elapsedMs: 5_081_000, timerMs: 3_365_000, distanceCm: 2_503_313)
			.build()

		let decoded = try decode(file)
		let source = try XCTUnwrap(decoded.messages.first as? LapMessage)
		XCTAssertEqual(source.totalTimerTime?.value, 3_365)

		let target = LapMessage(totalTimerTime: Measurement(value: 4_887, unit: UnitDuration.seconds))
		let copied = target.copyFields(from: source, excluding: [8])

		XCTAssertEqual(copied.fieldNumbers, [7, 9])
		XCTAssertTrue(copied.developerFields.isEmpty)
		XCTAssertEqual(target.architecture, .little)
		XCTAssertEqual(target.totalElapsedTime?.value, 5_081)
		XCTAssertEqual(target.totalTimerTime?.value, 4_887)
		XCTAssertEqual(try XCTUnwrap(target.totalDistance?.value), 25_033.13, accuracy: 0.001)
	}

	func testCopyFieldsIgnoresOtherMessageTypes() {
		let lap = LapMessage(totalTimerTime: Measurement(value: 10, unit: UnitDuration.seconds))
		let session = SessionMessage()
		let copied = session.copyFields(from: lap)
		XCTAssertTrue(copied.isEmpty)
	}

	// MARK: - Session setters and field removal

	func testSessionTrainingStressScoreAndIntensityFactorSetters() throws {
		let session = SessionMessage()
		session.setTrainingStressScore(53.6)
		session.setIntensityFactor(0.761)
		XCTAssertEqual(session.rawNumericValue(for: 35), 536)
		XCTAssertEqual(session.rawNumericValue(for: 36), 761)
		XCTAssertEqual(try XCTUnwrap(session.trainingStressScore?.value), 53.6, accuracy: 0.001)
		XCTAssertEqual(try XCTUnwrap(session.intensityFactor?.value), 0.761, accuracy: 0.0001)

		session.setIntensityFactor(nil)
		XCTAssertNil(session.intensityFactor)
	}

	func testLapSummaryFieldsUseFitProfileNumbers() {
		let lap = LapMessage(normalizedPower: Measurement(value: 209, unit: UnitPower.watts),
							 totalWork: Measurement(value: 613_746, unit: UnitEnergy.joules))
		XCTAssertEqual(lap.rawNumericValue(for: 33), 209, "Lap normalized_power is field 33")
		XCTAssertNil(lap.rawData(for: 32), "Field 32 is num_lengths")
		XCTAssertEqual(lap.rawNumericValue(for: 41), 613_746)
		XCTAssertEqual(lap.totalWork?.value, 613_746)
	}

	func testSessionTotalDescentIsStored() {
		let session = SessionMessage(totalDescent: Measurement(value: 167, unit: UnitLength.meters))
		XCTAssertEqual(session.rawNumericValue(for: 23), 167)
		XCTAssertEqual(session.totalDescent?.value, 167)
	}

	func testMoveSpeedToStandardFields() {
		let lap = LapMessage(averageSpeed: Measurement(value: 7.439, unit: UnitSpeed.metersPerSecond),
							 maximumSpeed: Measurement(value: 12.4, unit: UnitSpeed.metersPerSecond))
		XCTAssertEqual(lap.fieldNumbers, [110, 111])
		lap.moveSpeedToStandardFields()
		XCTAssertEqual(lap.fieldNumbers, [13, 14])
		XCTAssertEqual(lap.rawNumericValue(for: 13), 7_439)
		XCTAssertEqual(lap.rawNumericValue(for: 14), 12_400)

		let session = SessionMessage(averageSpeed: Measurement(value: 7.439, unit: UnitSpeed.metersPerSecond),
									 maximumSpeed: Measurement(value: 70, unit: UnitSpeed.metersPerSecond))
		session.moveSpeedToStandardFields()
		XCTAssertEqual(session.rawNumericValue(for: 14), 7_439)
		XCTAssertEqual(session.rawNumericValue(for: 125), 70_000, "Too fast for the standard field, so it stays enhanced")
	}

	func testRemoveFields() {
		let lap = LapMessage(totalElapsedTime: Measurement(value: 10, unit: UnitDuration.seconds),
							 totalTimerTime: Measurement(value: 8, unit: UnitDuration.seconds))
		XCTAssertEqual(lap.fieldNumbers, [7, 8])
		lap.removeFields([7, 99])
		XCTAssertEqual(lap.fieldNumbers, [8])
	}

	// MARK: - Helpers

	private struct Decoded {
		var messages: [FitMessage]
		var fieldDescriptions: [FieldDescriptionMessage]
	}

	private func decode(_ data: Data, keepsUnknownMessages: Bool = false) throws -> Decoded {
		var decoder = FitFileDecoder(crcCheckingStrategy: .ignore, keepsUnknownMessages: keepsUnknownMessages)
		var messages: [FitMessage] = []
		var types = FitFileDecoder.defaultMessages
		types.append(PausedMessage.self)
		try decoder.decode(data: data, messages: types) { messages.append($0) }
		return Decoded(messages: messages.filter { ($0 is FileIdMessage) == false },
					   fieldDescriptions: decoder.fieldDescriptions)
	}

	private func encode(_ messages: [FitMessage], fieldDescriptions: [FieldDescriptionMessage] = []) throws -> Data {
		let developerDataIDs = messages.compactMap { $0 as? DeveloperDataIdMessage }
		let others = messages.filter { ($0 is DeveloperDataIdMessage) == false }
		let fileId = FileIdMessage(fileType: .activity)
		let encoder = FitFileEncoder(dataValidityStrategy: .none)
		return try encoder.encode(fileIdMessage: fileId,
								  messages: others,
								  developerDataIDs: developerDataIDs,
								  fieldDescriptions: fieldDescriptions).get()
	}

	private func assertRecord(_ record: RecordMessage, distanceM: Double, power: Double, file: StaticString = #filePath, line: UInt = #line) {
		XCTAssertEqual(record.distance?.value ?? -1, distanceM, accuracy: 0.001, file: file, line: line)
		XCTAssertEqual(record.power?.value, power, file: file, line: line)
	}
}

// MARK: - Test FIT file builder

/// Makes a small FIT file byte by byte.
///
/// Each message gets its own definition on local message type 0.
private final class FitTestFileBuilder {

	private var body = Data()

	@discardableResult
	func record(architecture: Endian,
				messageNumber: UInt16 = 20,
				timestamp: UInt32,
				distanceCm: UInt32,
				power: UInt16,
				developerField: (dataIndex: UInt8, fieldNumber: UInt8, value: UInt8)? = nil) -> FitTestFileBuilder {
		let fields: [(UInt8, UInt8, UInt8)] = [(253, 4, 0x86), (5, 4, 0x86), (7, 2, 0x84)]
		let devFields = developerField.map { [($0.fieldNumber, UInt8(1), $0.dataIndex)] } ?? []
		appendDefinition(architecture: architecture, messageNumber: messageNumber, fields: fields, devFields: devFields)

		var data = Data()
		data.append(bytes(timestamp, architecture))
		data.append(bytes(distanceCm, architecture))
		data.append(bytes(power, architecture))
		if let developerField {
			data.append(developerField.value)
		}
		appendData(data)
		return self
	}

	@discardableResult
	func lap(architecture: Endian, elapsedMs: UInt32, timerMs: UInt32, distanceCm: UInt32) -> FitTestFileBuilder {
		appendDefinition(architecture: architecture, messageNumber: 19, fields: [(7, 4, 0x86), (8, 4, 0x86), (9, 4, 0x86)], devFields: [])
		var data = Data()
		data.append(bytes(elapsedMs, architecture))
		data.append(bytes(timerMs, architecture))
		data.append(bytes(distanceCm, architecture))
		appendData(data)
		return self
	}

	@discardableResult
	func unknown(architecture: Endian, messageNumber: UInt16, fields: [(UInt8, [UInt8])]) -> FitTestFileBuilder {
		appendDefinition(architecture: architecture,
						 messageNumber: messageNumber,
						 fields: fields.map { ($0.0, UInt8($0.1.count), 0x0D) },
						 devFields: [])
		appendData(Data(fields.flatMap { $0.1 }))
		return self
	}

	@discardableResult
	func developerDataId(dataIndex: UInt8) -> FitTestFileBuilder {
		appendDefinition(architecture: .little, messageNumber: 207, fields: [(3, 1, 0x02)], devFields: [])
		appendData(Data([dataIndex]))
		return self
	}

	@discardableResult
	func fieldDescription(dataIndex: UInt8, fieldNumber: UInt8, name: String) -> FitTestFileBuilder {
		var nameBytes = Array(name.utf8)
		nameBytes.append(0)
		appendDefinition(architecture: .little,
						 messageNumber: 206,
						 fields: [(0, 1, 0x02), (1, 1, 0x02), (2, 1, 0x02), (3, UInt8(nameBytes.count), 0x07)],
						 devFields: [])
		var data = Data([dataIndex, fieldNumber, 0x02])
		data.append(contentsOf: nameBytes)
		appendData(data)
		return self
	}

	func build() -> Data {
		var header = Data([14, 0x20])
		header.append(bytes(UInt16(2027), .little))
		header.append(bytes(UInt32(body.count), .little))
		header.append(contentsOf: Array(".FIT".utf8))
		header.append(contentsOf: [0x00, 0x00])

		var file = header
		file.append(body)
		file.append(contentsOf: [0x00, 0x00])
		return file
	}

	private func appendDefinition(architecture: Endian,
								  messageNumber: UInt16,
								  fields: [(UInt8, UInt8, UInt8)],
								  devFields: [(UInt8, UInt8, UInt8)]) {
		body.append(devFields.isEmpty ? 0x40 : 0x60)
		body.append(0x00)
		body.append(architecture.rawValue)
		body.append(bytes(messageNumber, architecture))
		body.append(UInt8(fields.count))
		for field in fields {
			body.append(contentsOf: [field.0, field.1, field.2])
		}
		if devFields.isEmpty == false {
			body.append(UInt8(devFields.count))
			for field in devFields {
				body.append(contentsOf: [field.0, field.1, field.2])
			}
		}
	}

	private func appendData(_ data: Data) {
		body.append(0x00)
		body.append(data)
	}

	private func bytes<T: FixedWidthInteger>(_ value: T, _ architecture: Endian) -> Data {
		var ordered = architecture == .big ? value.bigEndian : value.littleEndian
		return Data(bytes: &ordered, count: MemoryLayout<T>.size)
	}
}
