Pod::Spec.new do |s|
  s.name = 'JieliOta'
  s.version = '2.6.0'
  s.summary = 'JieLi RCSP OTA with CoreBluetooth and automatic single-bank reconnect.'
  s.homepage = 'https://github.com/Jieli-Tech/iOS-JL_OTA'
  s.author = 'JieLi Technology'
  s.license = { :type => 'Apache-2.0', :file => 'LICENSE' }
  s.source = { :git => "#{s.homepage}.git", :tag => "v#{s.version}" }
  s.platform = :ios, '15.0'
  s.vendored_frameworks = %w[JLLogHelper JL_AdvParse JL_HashPair JL_OTALib].map do |name|
    "libs/Release#{s.version}/#{name}.xcframework"
  end
end
