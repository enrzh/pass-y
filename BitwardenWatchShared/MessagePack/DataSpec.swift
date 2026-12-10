import Foundation

public struct DataSpec {
    let name: String
    let isObj: Bool
    let isArray: Bool
    let dataSpecBuilder: DataSpecBuilder?

    public init(_ name: String, _ isObj: Bool, _ isArray: Bool, _ dataSpecBuilder: DataSpecBuilder?) {
        self.name = name
        self.isObj = isObj
        self.isArray = isArray
        self.dataSpecBuilder = dataSpecBuilder
    }
}

public class DataSpecBuilder: NSCopying {
    var specs: [DataSpec] = []
    var specsIterator: IndexingIterator<[DataSpec]>

    public init() {
        specsIterator = IndexingIterator(_elements: [])
    }

    public func build() -> DataSpecBuilder {
        specsIterator = specs.makeIterator()
        return self
    }

    public func next() -> DataSpec {
        specsIterator.next()!
    }

    public func copy(with _: NSZone? = nil) -> Any {
        let b = DataSpecBuilder()
        b.specs = specs
        return b.build()
    }
}
