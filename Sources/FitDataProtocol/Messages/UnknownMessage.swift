//
//  UnknownMessage.swift
//  FitDataProtocol
//
//  Created by Antony Gardiner on 28/11/26.
//

import Foundation
import DataDecoder

/// A FIT message that has no decoder class.
///
/// The decoder makes an `UnknownMessage` when `FitFileDecoder.keepsUnknownMessages` is true.
/// The message keeps the global message number, the field definitions, the raw field bytes, the architecture and the developer data.
/// The encoder writes the message back unchanged.
///
/// Use `messageNumber` to get the global message number. The class function `globalMessageNumber()` cannot give it,
/// because each instance can have a different number.
@available(swift 4.2)
@available(iOS 10.0, tvOS 10.0, watchOS 3.0, OSX 10.12, *)
open class UnknownMessage: FitMessage {

	/// The FIT "invalid" message number (0xFFFF). An `UnknownMessage` has no fixed number.
	public override class func globalMessageNumber() -> UInt16 { return 0xFFFF }

	/// The global message number of this message, as it is in the source file.
	private(set) public var messageNumber: UInt16 = 0xFFFF

	/// The field numbers of this message, in ascending order.
	public var fieldNumbers: [UInt8] {
		fieldDict.keys.sorted()
	}

	/// The raw bytes of one field, in the architecture of the message.
	///
	/// - Parameter fieldNumber: The field number.
	/// - Returns: The raw bytes, or nil if the message has no such field.
	public func rawData(for fieldNumber: UInt8) -> Data? {
		fieldDataDict[fieldNumber]
	}

	/// Makes an `UnknownMessage` from a data message.
	///
	/// - Parameters:
	///   - fieldData: The field data of the data message.
	///   - definition: The definition message of the data message.
	internal convenience init(fieldData: FieldData, definition: DefinitionMessage) {
		self.init()

		var fieldDecoder = DecodeData()
		for fieldDefinition in definition.fieldDefinitions {
			let data = fieldDecoder.decodeData(fieldData.fieldData, length: Int(fieldDefinition.size))
			fieldDict[fieldDefinition.fieldDefinitionNumber] = fieldDefinition
			fieldDataDict[fieldDefinition.fieldDefinitionNumber] = data
		}

		messageNumber = definition.globalMessageNumber
		architecture = definition.architecture
		devFieldDefinitions = definition.developerFieldDefinitions

		let devData = decodeDeveloperData(data: fieldData, definition: definition)
		developerData = devData.isEmpty ? nil : devData
	}

	/// Decode Message Data into FitMessage
	///
	/// - Parameters:
	///   - fieldData: FileData
	///   - definition: Definition Message
	/// - Returns: FitMessage Result
	override func decode<F>(fieldData: FieldData, definition: DefinitionMessage) -> Result<F, FitDecodingError> where F: FitMessage {
		guard let message = UnknownMessage(fieldData: fieldData, definition: definition) as? F else {
			return .failure(FitDecodingError.invalidDataMessageSize)
		}
		return .success(message)
	}

	/// Encodes the Definition Message for FitMessage
	///
	/// - Parameters:
	///   - fileType: FileType
	///   - dataValidityStrategy: Validity Strategy
	/// - Returns: DefinitionMessage Result
	internal override func encodeDefinitionMessage(fileType: FileType?, dataValidityStrategy: FitFileEncoder.ValidityStrategy) -> Result<DefinitionMessage, FitEncodingError> {
		let fields = fieldDict.sorted { $0.key < $1.key }.map { $0.value }

		guard fields.isEmpty == false else { return .failure(encodeNoPropertiesAvailable()) }

		let defMessage = DefinitionMessage(architecture: architecture,
										   globalMessageNumber: messageNumber,
										   fields: UInt8(fields.count),
										   fieldDefinitions: fields,
										   developerFieldDefinitions: devFieldDefinitions)
		return .success(defMessage)
	}

	/// Encodes the Message into Data
	///
	/// - Parameters:
	///   - localMessageType: Message Number, that matches the defintions header number
	///   - definition: DefinitionMessage
	/// - Returns: Data Result
	internal override func encode(localMessageType: UInt8, definition: DefinitionMessage) -> Result<Data, FitEncodingError> {
		guard definition.globalMessageNumber == messageNumber else {
			return .failure(encodeWrongDefinitionMessage())
		}
		return encodeMessageFields(localMessageType: localMessageType)
	}
}
