//
//  FitMessage.swift
//  FitDataProtocol
//
//  Created by Kevin Hoogheem on 1/27/18.
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in
//  all copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
//  THE SOFTWARE.

import Foundation
import DataDecoder
import FitnessUnits


/// Message Validator
internal protocol MessageValidator {
    
    // kah - Result<Bool, FitEncodingError>
    
    /// Validate Message
    ///
    /// - Parameters:
    ///   - fileType: FileType the Message is being used in
    ///   - dataValidityStrategy: Data Validity Strategy
    /// - Throws: FitError
    func validateMessage(fileType: FileType?, dataValidityStrategy: FitFileEncoder.ValidityStrategy) throws
}

/// Base Class for FIT Messages
@available(swift 4.2)
@available(iOS 10.0, tvOS 10.0, watchOS 3.0, OSX 10.12, *)
open class FitMessage {
    internal var fieldDict: [UInt8: FieldDefinition] = [UInt8: FieldDefinition]()
    internal var fieldDataDict: [UInt8: Data] = [UInt8: Data]()
    internal var architecture: Endian = .little
    internal var developerData: [DeveloperDataType]?
    
	/// For encoding we need to know the field definition
	internal var devFieldDefinitions: [DeveloperFieldDefinition] = []
	
    /// Developer Data Values
    internal(set) public var developerValues: [DeveloperDataBox] = [DeveloperDataBox]()
    
    /// FIT Message Global Number
    public class func globalMessageNumber() -> UInt16 {
        fatalError("*** You must override in your class.")
    }

    /// The global message number of this message.
    ///
    /// For most messages this is `globalMessageNumber()` of the class.
    /// An `UnknownMessage` returns the number from the source file.
    public var globalNumber: UInt16 {
        type(of: self).globalMessageNumber()
    }
    
    public required init() {}
    
    internal convenience init(fieldDict: [UInt8: FieldDefinition], fieldDataDict: [UInt8: Data], architecture: Endian) {
        self.init()
        
        self.fieldDict = fieldDict
        self.fieldDataDict = fieldDataDict
        self.architecture = architecture
    }
    
    /// Decode Message Data into FitMessage
    ///
    /// - Parameters:
    ///   - fieldData: FileData
    ///   - definition: Definition Message
    /// - Returns: FitMessage Result
    internal func decode<F: FitMessage>(fieldData: FieldData, definition: DefinitionMessage) -> Result<F, FitDecodingError> {
        fatalError("*** You must override in your class.")
    }
    
    /// Encodes the Definition Message for FitMessage
    ///
    /// - Parameters:
    ///   - fileType: FileType
    ///   - dataValidityStrategy: Validity Strategy
    /// - Returns: DefinitionMessage Result
    internal func encodeDefinitionMessage(fileType: FileType?, dataValidityStrategy: FitFileEncoder.ValidityStrategy) -> Result<DefinitionMessage, FitEncodingError> {
        return.failure(FitEncodingError.notSupported)
    }
    
    /// Encodes the Message into Data
    ///
    /// - Parameters:
    ///   - localMessageType: Message Number, that matches the defintions header number
    ///   - definition: DefinitionMessage
    /// - Returns: Data Result
    internal func encode(localMessageType: UInt8, definition: DefinitionMessage) -> Result<Data, FitEncodingError> {
        return.failure(FitEncodingError.notSupported)
    }
    
}

//MARK: - Standard Decodes
internal extension FitMessage {
    
    func decodeDeveloperData(data: FieldData, definition: DefinitionMessage) -> [DeveloperDataType] {
        
        var devDecoder = DecodeData()
        var devDataTypes = [DeveloperDataType]()
        let arch = definition.architecture
        
        for definition in definition.developerFieldDefinitions {
            let devdata = devDecoder.decodeData(data.developerFieldData, length: Int(definition.size))
            let devType = DeveloperDataType(architecture: arch,
                                            fieldNumber: definition.fieldNumber,
                                            dataIndex: definition.dataIndex,
                                            data: devdata)
            
            devDataTypes.append(devType)
        }
        
        return devDataTypes
    }
	
	/// Encodes the developer data of this message.
	///
	/// The definition message states one entry for each item in `devFieldDefinitions`.
	/// This function writes exactly `size` bytes for each entry, in the same order, so the data always agrees with the definition.
	/// It finds the data by field number and developer data index.
	/// If there is no data for an entry, or the data has a different size, it writes invalid bytes (0xFF) to fill the space.
	///
	/// - Returns: The encoded developer data.
	func encodeDeveloperData() -> Data {

		var devData = Data()

		for devFieldDefinition in devFieldDefinitions {

			let size = Int(devFieldDefinition.size)

			guard let devDataType = self.developerData?.first(where: {
				$0.fieldNumber == devFieldDefinition.fieldNumber && $0.dataIndex == devFieldDefinition.dataIndex
			}), devDataType.data.count == size else {
				devData.append(Data(repeating: 0xFF, count: size))
				continue
			}

			devData.append(devDataType.data)
		}

		return devData
	}
}

// MARK: - Byte order of field data
internal extension FitMessage {

	/// Changes the byte order of one field from little-endian to the architecture of this message.
	///
	/// The field wrappers always encode new values as little-endian.
	/// A decoded message keeps the byte order of its source file, which can be big-endian.
	/// Call this function after you set a field on such a message.
	///
	/// - Parameter fieldNumber: The field to change.
	func convertLittleEndianField(toArchitecture fieldNumber: UInt8) {
		guard architecture == .big,
			  let definition = fieldDict[fieldNumber],
			  let data = fieldDataDict[fieldNumber] else {
			return
		}
		fieldDataDict[fieldNumber] = data.swappingByteOrder(for: definition)
	}
}

internal extension Data {

	/// Reverses the bytes of each value in the field data.
	///
	/// A field can hold an array of values. The function reverses each value on its own.
	/// It does not change data of types that have no byte order (for example strings and single bytes).
	///
	/// - Parameter definition: The field definition that gives the base type.
	/// - Returns: The data with the opposite byte order.
	func swappingByteOrder(for definition: FieldDefinition) -> Data {
		let valueSize = definition.baseType.size
		guard definition.baseType.hasEndian, valueSize > 1, count % valueSize == 0 else {
			return self
		}
		var result = Data(capacity: count)
		var start = startIndex
		while start < endIndex {
			let end = index(start, offsetBy: valueSize)
			result.append(contentsOf: self[start..<end].reversed())
			start = end
		}
		return result
	}
}

// MARK: - Raw field access

public extension FitMessage {

	/// The byte order of the raw field data.
	var byteOrder: Endian {
		architecture
	}

	/// The field numbers of this message, in ascending order.
	var fieldNumbers: [UInt8] {
		fieldDict.keys.sorted()
	}

	/// The raw bytes of one field, in the byte order of the message.
	///
	/// - Parameter fieldNumber: The field number.
	/// - Returns: The raw bytes, or nil if the message has no such field.
	func rawData(for fieldNumber: UInt8) -> Data? {
		fieldDataDict[fieldNumber]
	}

	/// The raw number of one field, without scale and offset.
	///
	/// For example, a distance field with scale 100 returns centimeters.
	/// The function reads one value of an integer or float base type.
	///
	/// - Parameter fieldNumber: The field number.
	/// - Returns: The raw number. Nil if the field is missing, holds the invalid value of its type, holds more than one value, or is not a number (for example a string).
	func rawNumericValue(for fieldNumber: UInt8) -> Double? {
		guard let definition = fieldDict[fieldNumber],
			  let data = fieldDataDict[fieldNumber],
			  data.count == definition.baseType.size else {
			return nil
		}
		let bytes = architecture == .big ? Array(data.reversed()) : Array(data)
		var value: UInt64 = 0
		for (index, byte) in bytes.enumerated() {
			value |= UInt64(byte) << (8 * UInt64(index))
		}

		switch definition.baseType {
		case .enumtype, .uint8, .byte:
			return value == 0xFF ? nil : Double(value)
		case .uint8z:
			return value == 0 ? nil : Double(value)
		case .sint8:
			return value == 0x7F ? nil : Double(Int8(truncatingIfNeeded: value))
		case .uint16:
			return value == 0xFFFF ? nil : Double(value)
		case .uint16z:
			return value == 0 ? nil : Double(value)
		case .sint16:
			return value == 0x7FFF ? nil : Double(Int16(truncatingIfNeeded: value))
		case .uint32:
			return value == 0xFFFF_FFFF ? nil : Double(value)
		case .uint32z:
			return value == 0 ? nil : Double(value)
		case .sint32:
			return value == 0x7FFF_FFFF ? nil : Double(Int32(truncatingIfNeeded: value))
		case .uint64:
			return value == 0xFFFF_FFFF_FFFF_FFFF ? nil : Double(value)
		case .uint64z:
			return value == 0 ? nil : Double(value)
		case .sint64:
			return value == 0x7FFF_FFFF_FFFF_FFFF ? nil : Double(Int64(truncatingIfNeeded: value))
		case .float32:
			let float = Float(bitPattern: UInt32(truncatingIfNeeded: value))
			return value == 0xFFFF_FFFF ? nil : Double(float)
		case .float64:
			return value == 0xFFFF_FFFF_FFFF_FFFF ? nil : Double(bitPattern: value)
		case .string, .unknown:
			return nil
		}
	}

	/// Removes fields from this message.
	///
	/// - Parameter fieldNumbers: The fields to remove. Field numbers that the message does not have are ignored.
	func removeFields(_ fieldNumbers: Set<UInt8>) {
		for fieldNumber in fieldNumbers {
			fieldDict.removeValue(forKey: fieldNumber)
			fieldDataDict.removeValue(forKey: fieldNumber)
		}
	}

	/// The developer fields of this message, in the order of the definition.
	var developerFieldKeys: [FitMessageDeveloperFieldKey] {
		devFieldDefinitions.map { FitMessageDeveloperFieldKey(dataIndex: $0.dataIndex, fieldNumber: $0.fieldNumber) }
	}

	/// The raw bytes of one developer field.
	///
	/// - Parameter key: The developer field.
	/// - Returns: The raw bytes, or nil if the message has no data for this field.
	func rawDeveloperData(for key: FitMessageDeveloperFieldKey) -> Data? {
		developerData?.first { $0.dataIndex == key.dataIndex && $0.fieldNumber == key.fieldNumber }?.data
	}
}

// MARK: - Copy fields from another message

/// The result of `FitMessage.copyFields(from:excluding:)`.
///
/// It lists the fields that the function copied, so the caller can show which values are not calculated again.
public struct FitMessageCopiedFields: Equatable {

	/// The field numbers that were copied.
	public let fieldNumbers: [UInt8]

	/// The developer fields that were copied, as (developer data index, field number).
	public let developerFields: [FitMessageDeveloperFieldKey]

	/// True when nothing was copied.
	public var isEmpty: Bool {
		fieldNumbers.isEmpty && developerFields.isEmpty
	}
}

/// Identifies one developer field of a message.
public struct FitMessageDeveloperFieldKey: Hashable {

	/// The developer data index.
	public let dataIndex: UInt8

	/// The field definition number in the developer field description.
	public let fieldNumber: UInt8

	public init(dataIndex: UInt8, fieldNumber: UInt8) {
		self.dataIndex = dataIndex
		self.fieldNumber = fieldNumber
	}
}

public extension FitMessage {

	/// Copies fields from another message of the same type into this message.
	///
	/// The function copies each field of `source` that is not in `excluding`. A copied field replaces the field in this message.
	/// It also copies each developer field of `source` that this message does not have.
	///
	/// The copied values are raw values from `source`. The function does not calculate them again, so they can be out of date.
	/// If the two messages have a different architecture, the function changes the byte order of the copied fields.
	///
	/// - Parameters:
	///   - source: The message to copy from. It must have the same type as this message.
	///   - excluding: The field numbers that the function must not copy.
	/// - Returns: The fields that the function copied.
	@discardableResult
	func copyFields(from source: FitMessage, excluding: Set<UInt8> = []) -> FitMessageCopiedFields {

		guard type(of: source) == type(of: self) else {
			return FitMessageCopiedFields(fieldNumbers: [], developerFields: [])
		}

		var copiedFieldNumbers: [UInt8] = []

		for (fieldNumber, definition) in source.fieldDict.sorted(by: { $0.key < $1.key }) where excluding.contains(fieldNumber) == false {
			guard let data = source.fieldDataDict[fieldNumber] else {
				continue
			}
			fieldDict[fieldNumber] = definition
			fieldDataDict[fieldNumber] = source.architecture == architecture ? data : data.swappingByteOrder(for: definition)
			copiedFieldNumbers.append(fieldNumber)
		}

		var copiedDeveloperFields: [FitMessageDeveloperFieldKey] = []

		for definition in source.devFieldDefinitions {
			let key = FitMessageDeveloperFieldKey(dataIndex: definition.dataIndex, fieldNumber: definition.fieldNumber)

			let alreadyPresent = devFieldDefinitions.contains { $0.dataIndex == key.dataIndex && $0.fieldNumber == key.fieldNumber }
			guard alreadyPresent == false,
				  let sourceData = source.developerData?.first(where: { $0.dataIndex == key.dataIndex && $0.fieldNumber == key.fieldNumber }) else {
				continue
			}

			if developerData == nil {
				developerData = []
			}
			// Developer data keeps the architecture of its source, so the bytes do not change.
			developerData?.append(sourceData)
			devFieldDefinitions.append(definition)
			copiedDeveloperFields.append(key)
		}

		return FitMessageCopiedFields(fieldNumbers: copiedFieldNumbers, developerFields: copiedDeveloperFields)
	}
}

internal extension FitMessage {
    
    /// Create a FitError for Wrong DefinitionMessage for FitMessage
    ///
    /// - Parameter messageType: FitMessage Name
    /// - Returns: FitError
    func encodeWrongDefinitionMessage() -> FitEncodingError {
        return FitEncodingError.wrongDefinitionMessage("Wrong DefinitionMessage used for Encoding \(self.messageName)")
    }
    
    func encodeNoPropertiesAvailable() -> FitEncodingError {
        return FitEncodingError.noProperties("\(self.messageName) contains no Properties Available to Encode")
    }
    
    /// Name of the FitMessage
    var messageName: String {
        return String(describing: self)
    }
    
    /// Encode Message Fields
    /// - Parameter localMessageType: Local Message Type
    /// - Returns: Encoded Data Result
    func encodeMessageFields(localMessageType: UInt8) -> Result<Data, FitEncodingError> {
        let fields = self.fieldDataDict.sorted { $0.key < $1.key }.compactMap { $0.value }.joined()
        let msgData = Data(Array(fields))
        
        guard msgData.isEmpty == false else { return.failure(self.encodeNoPropertiesAvailable()) }
        
        return.success(encodedDataMessage(localMessageType: localMessageType, msgData: msgData))
    }
    
    /// Encoded Data Message with Header
    ///
    /// - Parameters:
    ///   - localMessageType: Local Message Type
    ///   - msgData: Message Data
    /// - Returns: Encoded DataMessage
    private func encodedDataMessage(localMessageType: UInt8, msgData: Data) -> Data {
        var encodedMsg = Data()
        
        let recHeader = RecordHeader(localMessageType: localMessageType,
                                     isDataMessage: true).normalHeader
        encodedMsg.append(recHeader)
        encodedMsg.append(msgData)
        
        return encodedMsg
    }
}

//MARK: - Preferred Values
internal extension FitMessage {
    
    /// Pick a Preferred Value
    ///
    ///  If the Preferred is nil it will use the fallback else nil
    ///
    /// - Parameter preferred: preferred value to use
    /// - Parameter fallbakck: fallback value to use
    func preferredField<T>(preferred: Measurement<T>?, fallbakck: Measurement<T>?) -> Measurement<T>? {
        return preferred != nil ? preferred : fallbakck
    }
}

// MARK: - Add developer data to a fit message
public extension FitMessage {
	
	/// Added a developer data value to this message
	/// - Parameters:
	///   - devData: the value of the dev data
	///   - dataIndex: index of the developer.
	///   - fieldNumber: the index of the field description to use for this data.
	@discardableResult
	func addDeveloperData<T>(value: T, fieldDescription: FieldDescriptionMessage) -> Bool {
		
		guard let data = fieldDescription.encode(value: value) else {
			return false
		}
		
		guard let fieldNumber = fieldDescription.definitionNumber,
			  let dataIndex = fieldDescription.dataIndex else {
			return false
		}
		
		if developerData == nil {
			developerData = []
		}
		let developerDataType = DeveloperDataType(architecture: architecture,
												  fieldNumber: fieldNumber,
												  dataIndex: dataIndex,
												  data: data)
		developerData?.append(developerDataType)
		
		let devFieldDef = DeveloperFieldDefinition(fieldNumber: fieldNumber,
												   size: UInt8(data.count),
												   dataIndex: dataIndex)
		devFieldDefinitions.append(devFieldDef)
		
		return true
	}
}
