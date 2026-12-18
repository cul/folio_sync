# frozen_string_literal: true

require 'csv'

# One-time batch update of the 880 fields of all 965anticaste records
namespace :one_time_anticaste_records_update do
  desc 'Save the instance ID and HRID of every 965anticaste record to a CSV file'
  task collect: :environment do
    client = FolioSync::Folio::Client.instance
    csv_file_path = Rails.root.join('tmp/965anticaste_records.csv')
    query = { query: 'identifiers.value="965anticaste"', limit: 500, offset: 0, expandAll: true }

    instances = {}
    total_records = nil
    loop do
      response = client.get('/search/instances', query)
      total_records = response['totalRecords']
      response['instances'].each { |instance| instances[instance['id']] = instance }

      query[:offset] += query[:limit]
      break if query[:offset] >= total_records
    end

    CSV.open(csv_file_path, 'w') do |csv|
      csv << ['instance_id', 'hrid']
      instances.each_value { |instance| csv << [instance['id'], instance['hrid']] }
    end

    puts "Warning: FOLIO reported #{total_records} records, but #{instances.size} were collected" if instances.size != total_records
  end

  task update_880: :environment do
    client = FolioSync::Folio::Client.instance
    instance_id = ENV['instance_id']
    # We're on mod-quick-marc-7.0.0
    record = client.get('/records-editor/records', { externalId: instance_id })

    # Temp: detect the first 880 field for testing purposes
    field = record['fields'].find { |f| f['tag'] == '880' }
    puts "Field #{field}"
    subfield_6 = /\$6\s*[^$]*?(?=\s*\$|\z)/
    abort "Record #{instance_id} has no 880 field with a $6 subfield" unless field && field['content'].match?(subfield_6)

    puts "Before: #{field['content']}"
    field['content'] = field['content'].sub(subfield_6) { |old_subfield_6| "#{old_subfield_6}/#{ENV['value']}" }
    puts "After:  #{field['content']}"

    record['_actionType'] = 'edit'
    record['relatedRecordVersion'] = client.find_instance_record(instance_record_id: instance_id)['_version']
    client.put("/records-editor/records/#{record['parsedRecordId']}", record)
  rescue Faraday::Error => e
    abort "Update failed: #{e.message}: #{e.response}"
  end
end
